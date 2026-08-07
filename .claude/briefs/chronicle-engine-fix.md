# Brief: chronicle-engine-fix — engine review 修正輪（N1/N2/N3/N4/N7）

## 目標

code-reviewer 對 wt/chronicle/engine 判 PASS 帶 minor，修其中五條客觀項：

- **F1（N1）假防護**：`tests/chapter_db_tests.gd:297-304` `_test_reload_smoke` 清空 `reload()` 也綠。修法照 reviewer：兩次斷言之間用既有 `_write_chapters()` 把同一 fixture 檔覆寫成兩章，斷言 `all_chapters().size()` 從 1 變 2——證明真的重讀磁碟。
- **F2（N2）art 成功路徑零覆蓋**：(a) `ChapterDB.validate_data()` 加正例測試——fixture 章帶 `"art": "ev_dock"`（真檔存在於 assets/art/events/）→ 不報錯；(b) `tests/chronicle_scene_tests.gd` 加場景正例——解鎖章帶真 art，斷言章首 TextureRect `visible == true` 且 `texture != null`。出貨的 data/chapters.json 兩章維持 `"art": ""` 不動（文案/配圖輪才填）。
- **F3（N3）**：`scenes/main_menu.gd` 檔頭 :10 與 :40 的「three-way」措辭改為與 :19-21 一致的 four-way 敘述（只動註解）。
- **F4（N4）**：`tests/main_menu_gate_tests.gd` 檔頭 :2 「three-way」措辭更新；`_test_gate_allows_start_when_all_three_are_clean` 改名 `..._all_four_...`（測試名與敘述對齊現況，斷言內容不動）。
- **F5（N7）**：`tests/chapter_db_tests.gd:330` `size() == 2` 改 `size() >= 2`，斷言訊息明寫「本波出貨 2 章，加新章屬預期」。

## 範圍

tests/chapter_db_tests.gd、tests/chronicle_scene_tests.gd、scenes/main_menu.gd（僅註解）、tests/main_menu_gate_tests.gd（僅註解與測試名）。

## 工作環境

- 工作目錄：/Users/mike/Documents/self/my-game-wt-chronicle-engine（沿用，HEAD 應為 2178be1——開工先確認）
- 分支：wt/chronicle/engine；git 一律 `git -C` 顯式路徑；不 merge、不 push、不切分支
- 快取已建；Godot 4.7 CLI：godot

## Seam（測試邊界）

同前輪：ChapterDB 純資料層 fixture 驅動；場景層 instantiate + propagate_call。

## 驗收標準（可執行）

1. 全套 ALL TESTS PASSED。
2. **變異必紅**（cp 備份、先證套上、逐發回報）：
   - a. `ChapterDB.reload()` 函式體清空（return 早退）→ F1 新斷言必紅（這正是 reviewer 證明假防護的變異，修完必須擋得住）。
   - b. `scenes/chronicle.gd` `_load_art()` 成功分支改為永遠 `visible = false` → F2(b) 必紅。
3. 肉眼查核：F3/F4 全檔 grep 無殘留「three-way」；F5 訊息含預期說明。
4. commit（訊息對應 F 編號）。

## 紀律

- 變異先證套上再看紅綠；cp 還原；FAIL 走 stderr 用 2>&1。
- 只動範圍四檔；N5/N6/N8 是 backlog，不順手修。
- 規則互斥停下 SendMessage 回報 main。**brief 前提與現況不符也算互斥**——先回報再動工（上輪的教訓）。

## 禁止事項

- 不動 src/、data/、scenes/chronicle.*、translations/；不 push；不用 git add .、不用 --force 類參數

## 回報格式

done 時必附：1. commit hash + diff --stat（基準 2178be1）；2. 測試/變異實際輸出；3. 驗收逐條對照；4. 張力/偏離與順路發現（無則明寫「無」）；5. SendMessage 送 main（帶 summary），idle 不算回報。
