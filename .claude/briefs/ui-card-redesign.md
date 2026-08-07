# Brief: ui-card-redesign — 事件卡置中改版（方案 A）+ 資源變動文本提示

## 目標

Mike 玩 demo 後的手感回饋，方案 A 定案。事件畫面改成置中的「羊皮紙事件卡」，沈浸感優先：

1. **事件卡容器置中**：畫面中央一張卡（PanelContainer 或等效），深色羊皮紙卡面（可用純色 StyleBoxFlat 近似：深羊皮紙底 #2b2420 系、墨黑邊框、圓角小或無），寬度上限約 720px、隨視窗縮放（專案 UI 基準 1280x720 起跳可縮放）。
2. **插圖大幅放大**：EventArt 置於卡內頂部，最小高度從 96 提到約佔卡高一半（建議 custom_minimum_size.y ≈ 320，keep-aspect-centered 維持）。
3. **敘事文字與選項置中**：TextLabel 水平置中（horizontal_alignment center + autowrap 維持）、ChoicesContainer 內按鈕置中排列、寬度跟文字欄一致。
4. **背景壓暗保留**：BackgroundTexture 仍載 menu.png，但 modulate 壓暗（建議 Color(0.35, 0.33, 0.32) 附近），退成氛圍底紋，不與事件卡搶戲。
5. **字體全面換 Noto Serif TC**：從 Google Fonts 下載 Noto Serif TC（OFL 授權）Regular + Bold 兩個 weight，連同 OFL.txt 放 assets/fonts/noto_serif_tc/ 並 commit。建立 assets/theme/game_theme.tres，default font 指到它、default font size 約 18；文字色調對齊美術方向：正文羊皮紙米色（#d8c9a8 系）、資源列同色、血紅 #8b1a1a 系僅作強調（選項 hover / 資源損失）。theme 套在 event 場景根節點；ending.tscn 根節點也套同一個 theme（只吃字體字色，不動 ending 的版面）。
6. **選擇後資源變動文本提示（新功能）**：玩家按下選項後，把 EventState.choose() 回傳 applied 裡的實際變動（hp_delta、san_delta、added_item、removed_item——注意這些是 clamp 後的實際值，見 src/events/event_state.gd:435-459，**不得**改讀 choice 原始 effects）組成一行文本，顯示在新事件卡頂部（插圖上方或資源列下方，一個新 Label 節點），直到下一次選擇才更新；沒有任何變動（或第一個事件）時隱藏。
   - 新增 i18n keys（translations/strings.csv 的 ui.event.* 區塊內、緊接既有 ui.event 列之後）：
     - ui.event.feedback.hp_loss → en "Flesh remembers: HP -%d" / zh 「血肉記下了這一筆——生命 −%d」
     - ui.event.feedback.hp_gain → en "Breath returns: HP +%d" / zh 「喘息回到胸口——生命 +%d」
     - ui.event.feedback.san_loss → en "Something in you erodes: SAN -%d" / zh 「某種東西悄悄剝落——理智 −%d」
     - ui.event.feedback.san_gain → en "The fog thins a little: SAN +%d" / zh 「霧稍稍退開——理智 +%d」
     - ui.event.feedback.item_gained → en "Taken: %s" / zh 「收入行囊：%s」
     - ui.event.feedback.item_lost → en "Given up: %s" / zh 「失去了：%s」
   - 多個變動用「 · 」串接成一行；道具名走既有道具名顯示的翻譯 key 慣例（自查現行做法，沿用，不要硬造）。
   - delta 為 0 的欄位不顯示（applied 沒動到就沒有該 key，用 has() 判斷）。損失片段用血紅色（選改動最小的做法）。

## 範圍

scenes/event.tscn、scenes/event.gd、assets/theme/game_theme.tres（新增）、assets/fonts/noto_serif_tc/（新增）、scenes/ending.tscn（僅套 theme 層級的改動）、translations/strings.csv（僅新增 ui.event.feedback.* 六列）、translations/*.translation（--import 重生後 commit）、相關測試檔。**不動 ev_ 開頭的任何 CSV 列**（另一工人平行在改，動了必衝突）。

## 工作環境

- 工作目錄：/Users/mike/Documents/self/my-game-wt-card-ui
- 分支：wt/event-card-ui/card-ui，commit 全留在此分支
- 不 merge、不 push、不切分支、不動 worktree 之外的目錄
- **開工第一步先跑 godot --headless --path . --import 建快取（約 1-2 分鐘），否則 headless 測試假性 Parse Error**
- Godot 4.7 CLI：godot；字體下載可用 curl（Google Fonts GitHub release 或 fonts.google.com 直鏈）

## Seam（測試邊界）

- 資源變動提示的邏輯核心（applied dict → 顯示字串組裝）抽成 event.gd 內可獨立呼叫的純函式（吃 applied Dictionary、回組好的字串或段列表），測試直接打這個函式，不經 UI 樹。
- UI 層（label 顯示/隱藏、場景載入）沿用既有 tests/event_peek_ui_tests.gd / tests/scene_smoke_tests.gd 的驅動方式。
- **既有測試有引用 event.tscn 節點路徑（$Layout/...）**：改版時能保留的節點名盡量保留；必須改的，同 commit 內把測試對齊，並在回報列出每一處路徑改動。

## 驗收標準（可執行）

1. 全套 godot --headless --path . -s res://tests/run_tests.gd → ALL TESTS PASSED。
2. 新增測試至少涵蓋：
   - a. 組裝函式：只有 san_delta=-7 → 輸出含理智提示且不含生命/道具片段；hp_delta 與 san_delta 同時有 → 兩段都在；applied 無任何 delta key → 空（label 會隱藏）。
   - b. **clamp 事實**：SAN 剩 2 時選 san:-7 的選項，提示顯示 −2 而非 −7（用 EventState 真實 seam 驅動，不 mock）。
   - c. UI 層：choose 後 feedback label visible 且文字非空；開局第一個事件 label 不可見。
3. **變異必紅**（每發先印套用片段證明、cp 備份還原、逐發回報紅在哪）：
   - a. 組裝函式改讀原始 effects 而非 applied（或把 delta 寫死 0）→ 2b 必紅。
   - b. feedback label 永遠 visible=false → 2c 必紅。
4. 字體落地查核：assets/fonts/noto_serif_tc/ 含字體檔兩 weight + OFL.txt；theme resource 引用它。
5. tools/capture_screens.gd 若可用，產一張事件畫面截圖附在回報（路徑即可）；不可用就註明並跳過，不修它（backlog 有記錄）。
6. commit（可多個，訊息說明對應上面第幾項）。

## 紀律

- 變異先證套上再看紅綠；還原用 cp 備份法，禁 git checkout --。FAIL 明細會走 stderr，抓紅用 2>&1 存檔再 grep。
- 節點路徑改動最小化；測試對齊只改觀察點，不改斷言強度。
- 色值/尺寸是建議值，可在 ±20% 內微調，超出要在回報說明理由。
- 規則互斥或無法同時滿足時，停下 SendMessage 回報 main。

## 禁止事項

- 不動 src/（讀可以，改不行）、data/*.json、ev_ 開頭 CSV 列、docs/
- 不動 main_menu / meta 場景（theme 只套 event + ending）
- 不 push；不用 git add .、不用 --force 類參數
- 字體只能用 OFL/公有領域授權，來源 URL 寫進回報

## 回報格式

done 時必附，缺一視同未完成：
1. commit hash 列表 + git diff --stat（基準：動工前 HEAD 1c64a66）
2. 測試 / 變異**實際執行輸出**（含「已套上」片段與還原證據）
3. 驗收標準逐條對照
4. 節點路徑改動清單（舊 → 新，對應哪個測試檔哪行）
5. 規則張力與偏離清單（無則明寫「無」）；順路發現清單（無則明寫「無」）
6. **SendMessage 主動送完整報告給 main（帶 summary）**，idle 不算回報；未獲回應就重送並標明重送
