# Brief: Wave 4b 修正輪 — review 打回項（feature/art-wiring 續作）

## 目標
修 2 BLOCKER（1024px 圖撐爆 720p 排版，戰鬥/獎勵按鈕出畫面）+ 測試判準與斷言強度。在 `feature/art-wiring`（HEAD 589791c）加 commit。

## 範圍
可動：`scenes/battle.tscn`、`scenes/main_menu.tscn`、`scenes/settlement.tscn`（僅 TextureRect 的 expand_mode）、`scenes/reward.gd`、`tests/art_wiring_tests.gd`、`tests/scene_smoke_tests.gd`。
不碰：其他一切。

## 修正項（reviewer 處方，照做；互斥/與現實不符 → SendMessage 回報）
1. **BLOCKER**：`battle.tscn` EnemySprite 加 `expand_mode = 1`（EXPAND_IGNORE_SIZE）。
2. **BLOCKER**：`reward.gd` 建卡圖 TextureRect 處加 `art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE`；順手補 `art.visible = true`（與 battle.gd 成功路徑一致）。
3. 三個場景的 BackgroundTexture 同樣加 `expand_mode = 1`（修構圖裁切）。
4. `art_wiring_tests.gd`：每個 id 的迴圈加第二條斷言 `ResourceLoader.exists(path)`（與執行期同判準；原 FileAccess 斷言保留守原始檔存在）。
5. `scene_smoke_tests.gd` 斷言強化：(a) battle 的 EnemySprite 與 reward 的卡圖 TextureRect `texture != null` 且 `visible`；(b) **排版守護**：battle 與 reward 的頂層 Layout `get_combined_minimum_size()` 寬高皆 ≤ 專案 viewport（1280×720）——此斷言在修正項 1/2 未修時必須紅。
6. `scene_smoke_tests.gd:13-15` 不實註解改寫（實測缺 .import 時 ResourceLoader.exists 回 false；.import 必須入庫）。
7. settlement 的 DimOverlay 保留（大腦裁定接受，與主選單一致）；`_load_background` 三份重複暫留（backlog）。

## 驗收標準（可執行）
1. 全套測試綠（附輸出）。
2. `--quit-after 2` 無 script error。
3. 變異紅→綠實跑（附紅綠輸出）：(i) 還原修正項 1（EnemySprite 拿掉 expand_mode）→ 排版守護斷言紅；(ii) 還原修正項 2 → reward 排版守護紅；(iii) 移走任一 `.import` 檔 → 新 ResourceLoader.exists 斷言紅（還原後綠）。
4. `git status` 乾淨。

## 紀律
/tdd（先寫排版守護看它對現狀紅，再修）。變異驗證後乾淨還原。

## 禁止事項
不動 png；不改 src/data；不重排場景層級（只加 expand_mode 屬性）；不 push；不動 dev/main；不碰 wip.md。

## 回報格式
done 必附：commit + diff --stat、三組變異紅→綠輸出、全套綠輸出、修正項逐條對照。
完成後**必須用 SendMessage 回 main（務必帶 summary 參數）**，不要只結束回合。
