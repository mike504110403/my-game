# Brief: meta-tree-ui — 輪迴畫面樹狀圖像化改版

## 目標

Mike 對現行輪迴畫面的裁定：「用圖片跟技能樹，不要單純的加點，要有樹狀跟合成，沈浸感要再更強」。合成機制在波 2；本任務把 meta 畫面改成**圖像化樹狀技能樹**，對齊事件卡改版的視覺語言（game_theme、羊皮紙、墨黑、血紅）。

1. **整體版面**：背景沿用 menu.png 壓暗（modulate 同 event.tscn 的 Color(0.35,0.33,0.32)）；套 assets/theme/game_theme.tres。頂部資源列：三系碎片餘額（圖示 assets/art/skill_tree/fragment_flesh/mind/vision.png 縮圖 + 數字，用 ui.meta.fragment_amount 格式）+ 完成輪迴數。
2. **樹狀技能樹（畫面主體）**：三條垂直枝（body/mind/reinc 各一欄），每節點一張圖示（assets/art/skill_tree/<node_id>.png），節點間畫**連線**表現 requires 前置關係（Line2D 或自繪 Control._draw()，選改動最小的）。節點狀態三態視覺：已購（全彩 + 血紅描邊）、可購（全彩、hover 血紅）、鎖定/不可購（降飽和壓暗——用 modulate，不要生成新圖）。點節點 → 顯示名稱/描述/成本（不足的系用血紅標「還缺 X」，資料來自 MemoryTree.missing_for()）＋購買鈕（可購才 enabled）。
3. **傳承庫**：維持列表但套新視覺（卡面 panel、字體、裝備/卸下鈕風格）；佔畫面側欄或下欄，波 2 會改合成檯，不用過度投資。
4. **手記入口鈕**：保留現有功能，套新視覺。
5. **econ API（已定，直接用）**：`MemoryTree.buy(id, save) -> {ok, reason}`（reason: insufficient_fragments/unknown_node/already_purchased/requires_not_met）；`MemoryTree.missing_for(id, save) -> {system: 缺額}`；`save.get("fragments", {})` 三系可省略；skill_tree.json cost 為 dict。scenes/meta.gd 有 `_format_cost()/_format_fragment_balance()` 私有 helper 可參考；需要轉 public 就直接改並在回報註明。
6. **i18n**：新 UI 字串（購買、還缺、已購、鎖定等）走 ui.meta.* key 進 CSV 並登記 UI_TRANSLATION_KEYS；既有 key 沿用。

## 範圍

scenes/meta.tscn、scenes/meta.gd、translations/strings.csv（僅新增 ui.meta.* 列）、translations/*.translation、src/data/event_db.gd（僅 UI_TRANSLATION_KEYS）、tests/meta_screen_tests.gd（節點路徑對齊 + 新增測試）、必要時新增 scenes/ 下的子場景或 helper script（命名照現有慣例）。

## 工作環境

- 工作目錄：/Users/mike/Documents/self/my-game-wt-meta-tree-ui（HEAD 應為 8521a48——開工先確認）
- 分支：wt/meta-synthesis/tree-ui；git 一律 `git -C` 顯式路徑；不 merge、不 push、不切分支
- **開工第一步 `godot --headless --path . --import`**；Godot 4.7 CLI：godot

## Seam（測試邊界）

- 節點三態判定邏輯（已購/可購/鎖定 + 缺額組字串）抽成可獨立呼叫的純函式（吃 save dict + node id，回狀態 enum/字串），測試直接打。
- UI 層沿用 meta_screen_tests.gd 既有驅動方式（instantiate + propagate_call + 按鈕壓擊）。
- **既有測試引用 meta.tscn 節點路徑**：能保留的節點名保留；必改的同 commit 對齊測試並回報清單。

## 驗收標準（可執行）

1. 全套 ALL TESTS PASSED。
2. 新測試至少涵蓋：a. 三態純函式（已購/可購/資源不足/前置未滿各一例，用真實 skill_tree.json 節點）；b. UI 層——初始畫面每個節點都有對應 TextureRect 且 texture 非 null；已購節點與鎖定節點 modulate 不同；點可購節點 → 購買鈕 enabled、點資源不足節點 → disabled 且缺額文字非空；買成功後節點轉已購態、餘額列刷新。
3. **變異必紅**：a. 三態函式恆回「可購」→ 鎖定/已購測試必紅；b. 連線繪製整段拿掉 → 對應測試必紅（連線存在性要有可測觀察點——節點對之間的 Line2D 數量或等效斷言）。
4. 肉眼可驗（給大腦與 Mike）：tools/ 若有截圖管線可用就附截圖；沒有就在回報描述版面結構。
5. commit（訊息對應項次）。

## 紀律

- 變異先證套上（印 diff 片段）再看紅綠；cp 還原；FAIL 走 stderr 用 2>&1。
- 視覺參數（縮圖尺寸、欄寬、間距）自行取捨但要在回報列出關鍵值；色值沿用 game_theme 既有值不新造。
- 規則互斥（含 brief 前提不符）停下 SendMessage 回報 main。

## 禁止事項

- 不動 src/meta/（econ 剛定稿；helper 轉 public 屬 scenes/meta.gd 範圍例外——若必須動 src/meta/ 先回報）、data/、docs/、event/chronicle/ending/main_menu 場景
- 不 push；不用 git add .、不用 --force 類參數

## 回報格式

done 必附：1. commit + diff --stat（基準 8521a48）；2. 測試/變異實際輸出；3. 驗收逐條；4. 節點路徑改動清單 + 關鍵視覺參數；5. 張力/偏離與順路發現（無則明寫「無」）；6. SendMessage 送 main（帶 summary），idle 不算回報，未獲回應重送並標明。
