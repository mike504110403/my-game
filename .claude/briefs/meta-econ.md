# Brief: meta-econ — 碎片經濟核心（掉落/成本/遷移）

## 目標

實作 ADR 0009（docs/adr/0009-fragment-economy.md）的經濟層。碎片三系 id：`flesh`（血肉）/`mind`（心神）/`vision`（預視）。

1. **data/skill_tree.json**：`"cost": int` 改為 `"cost": {"flesh": n, ...}`（0 的系省略）。12 節點定表（ADR 授權的精確表，照抄）：
   body_1 {flesh:6}｜body_2 {flesh:9}｜body_3 {flesh:14,mind:3}｜body_4 {flesh:20,vision:5}
   mind_1 {mind:6}｜mind_2 {mind:9}｜mind_3 {mind:14,flesh:3}｜mind_4 {mind:20,vision:5}
   reinc_1 {flesh:4,mind:4,vision:4}｜reinc_2 {vision:10,mind:5}｜reinc_3 {vision:16,flesh:5}｜reinc_4 {vision:22,mind:8,flesh:8}
2. **掉落**：`src/meta/memory_points.gd` 改造（或等價重構，保留檔案/類別演進脈絡）：`points_for_run` → `fragments_for_run(encounter_count, ending_id) -> Dictionary`——三系各 `floor(max(encounter_count,0)/3)`；結局對位 +4：ending_death→flesh、ending_calm→mind、ending_madness→vision；未知/空 ending 無加成。純函式、可單測。
3. **SaveStore**：`fragments: {flesh:int, mind:int, vision:int}` 新欄位（OPTIONAL 風格，照 visited_events 慣例：缺=零、不 quarantine、validate 只在有值時查形狀——非負 int、無未知 key）。**遷移**：load() 時若有 `memory_points>0` 且無 `fragments` → 點數 1:1 換碎片、三系均分、餘數給 flesh，寫入 fragments 並移除 memory_points key；有 fragments 就不再看 memory_points。遷移走既有 load 修復路徑慣例，失敗照舊隔離。
4. **MemoryTree**：`buy()` 改吃碎片（逐系檢查、逐系扣）；新增 `missing_for(node_id) -> Dictionary`（缺多少）供 UI 用。已購清單邏輯不變。
5. **RunSettlement**：結算改寫 fragments（union 進 save），summary 帶三系掉落明細；visited_events/achieved_endings 邏輯不動。
6. **scenes/meta.gd 最小適配**：現行文字列 UI 改顯示碎片成本與餘額（i18n：`ui.meta.fragment.flesh/mind/vision` 三 key + 成本格式 key，登記 UI_TRANSLATION_KEYS），只求不壞、樹狀圖像化是下一個工人的事——meta.tscn 結構盡量不動。
7. **ending.gd / main_menu.gd**：呼叫點跟上新簽名的最小改動。

## 範圍

data/skill_tree.json、src/meta/（memory_points/memory_tree/run_settlement/save_store）、scenes/meta.gd（最小）、scenes/ending.gd（呼叫點）、translations/strings.csv（ui.meta.fragment.* 等新 key）、src/data/event_db.gd（僅 UI_TRANSLATION_KEYS）、tests/、translations/*.translation。

## 工作環境

- 工作目錄：/Users/mike/Documents/self/my-game-wt-meta-econ（HEAD 62af0e5，開工先確認）
- 分支：wt/meta-synthesis/econ；git 一律 `git -C` 顯式路徑；不 merge、不 push、不切分支
- **開工第一步 `godot --headless --path . --import`**；Godot 4.7 CLI：godot

## Seam（測試邊界）

- fragments_for_run 純函式直測（三結局 + 未知 + 負數 encounter）。
- 遷移：手工構造舊檔 JSON（有 memory_points）→ load() → 斷言 fragments 正確、memory_points 移除、其餘欄位不動；已有 fragments 的檔不重遷移；壞形狀（負數/未知 key）隔離。
- buy/missing_for：真實 MemoryTree seam；不足時不扣任何一系（原子性）。
- 結算：真實 EventState → settle → save 全鏈。

## 驗收標準（可執行）

1. 全套 ALL TESTS PASSED（既有 meta 相關測試改期望值時逐一在回報列出理由）。
2. 變異必紅（cp 備份、先證套上、逐發回報）：a. 遷移餘數改給 vision → 遷移測試必紅；b. buy() 扣款改為只扣第一系 → 原子性/餘額測試必紅；c. 結局加成寫死 flesh → 對位測試必紅。
3. 舊檔相容照 visited_events 等級：缺 fragments 的新格式檔、含 memory_points 的舊檔、兩者都有的畸形檔（以 fragments 為準）各有測試。
4. commit（訊息對應項次）。

## 紀律

- SaveStore 慣例先讀再寫（P2b 失敗路徑那套）；брief 前提與現況不符停下回報。
- 變異先證套上；FAIL 走 stderr 用 2>&1。

## 禁止事項

- 不動 scenes/meta.tscn 結構（文字/欄位微調可）、chronicle/event 場景、data/events.json、heirlooms.json（波 2 才動）
- 不 push；不用 git add .、不用 --force 類參數

## 回報格式

done 必附：1. commit + diff --stat（基準 62af0e5）；2. 測試/變異實際輸出；3. 驗收逐條；4. **對 UI 工人的 API 摘要**（MemoryTree 新簽名、fragments 取得方式、i18n key 清單）；5. 張力/偏離與順路發現（無則明寫「無」）；6. SendMessage 送 main（帶 summary），idle 不算回報。
