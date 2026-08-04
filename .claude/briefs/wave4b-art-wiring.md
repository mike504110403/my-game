# Brief: Wave 4b 收尾 — 美術接線（feature/art-wiring）

## 目標
把 `assets/art/` 的 43 張圖接進遊戲 UI：主選單/戰鬥背景、敵人立繪、獎勵畫面卡圖。手牌維持文字按鈕（本波不做卡面重設計）。

## 範圍
可動：`scenes/**`（main_menu/battle/reward/settlement 的 .tscn 與 .gd）、`tests/**`、`assets/art/**/*.import`（首次 `godot --headless --path . --import` 會為所有 png 生成 .import——**全部一起 commit**，漏了別人 clone 會重生成造成髒 working tree）、`translations/strings.csv`（僅在需要新 UI key 時，改後重跑 --import 並 commit .translation）。
不碰：`src/**`、`data/**`、`tools/`、`docs/`、png 本體。

## 規格（照此實作；規則互斥或與現實不符 → 停下用 SendMessage 回 main 回報）
1. **主選單**：`assets/art/bg/menu.png` 做背景（TextureRect，keep aspect covered，置於最底層）；既有標題/按鈕保持可讀（必要時加半透明黑色壓暗層）。
2. **戰鬥場景**：`bg/battle.png` 背景 + 敵人立繪（`enemies/<enemy_id>.png`，依 setup 的敵人 id 載入，置於敵人資訊附近、尺寸適中不擋 UI）。立繪缺檔（未來新敵人沒圖）→ 隱藏 TextureRect、push_error，**不得 crash**。
3. **獎勵畫面**：3 個獎勵選項各顯示對應卡圖（`cards/<card_id>.png`）+ 既有名稱/敘述/費用文字；缺圖同樣隱藏不 crash。跳過鈕不變。
4. **結算畫面**：背景用 `bg/menu.png`（與主選單一致）。
5. 圖片載入一律 `load("res://assets/art/...")` 包在存在性檢查後（`ResourceLoader.exists`）。
6. **美術完整性測試**（新增，headless 可跑）：迴圈 CardDB 全部卡 id 與敵人 id，斷言 `res://assets/art/cards/<id>.png` / `enemies/<id>.png` 存在（用 FileAccess.file_exists 對原始檔）。變異驗收：暫時改名任一 png → 該斷言紅（實跑附輸出，改回後綠）。
7. 所有新玩家可見字串（若有）走 tr() + 雙語 + UI_TRANSLATION_KEYS——但本波預期不需要新字串。

## 驗收標準（可執行）
1. `godot --headless --path . -s res://tests/run_tests.gd` 全綠（附輸出）。
2. `godot --headless --path . --quit-after 2` 無 script error。
3. 變異紅→綠：規格 6 的 png 改名變異（附紅綠輸出）。
4. `git status` 乾淨（所有 .import 已 commit——用 `--import` 後再確認一次）。
5. 4 個場景 headless instantiate + _ready 無錯誤（沿用既有 smoke 手法）。

## 紀律
/tdd。從當前 dev HEAD（95057fb）切 `feature/art-wiring`。變異驗證後還原乾淨。

## 禁止事項
不改 png；不做手牌卡面視覺重設計；不動邏輯層；不 push；不動 dev/main；不碰 `.claude/wip.md`。

## 回報格式
done 時必附：1. commit + `git diff --stat dev..HEAD`；2. 變異紅→綠輸出 + 全套綠輸出 + smoke 輸出；3. 驗收逐條對照。
完成後**必須用 SendMessage 回 main（務必帶 summary 參數）**送出完整回報，不要只結束回合。
