# Brief: Wave 4a — 內容擴充（feature/content-fill）

## 目標
卡池 14→32 張、敵人 4→9 隻、起始牌組改 starter 制、平衡粗調。純資料 + 翻譯 + 必要的最小程式配套；美術另由大腦處理（Wave 4b），本輪不碰圖。

## 範圍
可動：`data/cards.json`、`data/enemies.json`、`translations/strings.csv`（新卡/敵人 name/desc，en+zh_TW；改後重跑 `godot --headless --path . --import` 並一起 commit）、`src/data/card_db.gd`（**僅** cards schema 驗證新增 optional `starter_count` int ≥0）、`src/run/run_state.gd`（**僅** setup_run 的起始牌組改由 starter_count 組成）、`tests/**`。
不碰：`src/battle/battle_state.gd`（預設牌組行為不動——只有測試在用）、`scenes/**`、`tools/`、`docs/`、`.claude/`、`project.godot`、`data/relics.json`。

## Seam（測試邊界）
既有 RunState / BattleState / CardDB 公開介面。測試入口不變：`godot --headless --path . -s res://tests/run_tests.gd` 末行 `ALL TESTS PASSED`（現 253 條斷言）。

## 規則規格（照此實作；規則互斥或與現實不符 → 停下用 SendMessage 回 main 回報，不得自行取捨）

### 起始牌組（大腦已決策）
- card schema 新增 optional `starter_count`（int ≥0，缺省 0）。CardDB 驗證：非 int 或 <0 → validate 錯誤。
- `setup_run()` 起始牌組改為「每張卡重複 `starter_count` 張」，**總計必須恰為 10 張**（`strike`×4、`defend`×4，另外 2 張由你從新舊 common 非 madness 卡挑 2 種各 ×1）。madness 卡 starter_count 一律 0。
- 起始牌組空（資料壞）→ setup_run 錯誤（沿用既有防護，訊息可改寫）。

### 卡池（總計 32 張；既有 14 張保留不改，除非要設 starter_count）
- 分佈：attack 11、skill 10、power 5、madness 6。
- 褻瀆卡（`san_cost > 0`）全池 ≥6 張，且新卡中 attack/skill/power 各至少 1 張褻瀆。
- 全部走既有 schema：effects op 僅 `damage/block/draw/energy/san_damage/heal/apply_status`；`apply_status` **必帶顯式 `status`**（僅 strength/vulnerable）；target 僅 enemy/self/all_enemies。cost 0–3。
- madness 新卡是負面卡（自傷/掉 SAN/廢牌類），符合「瘋狂」語意。
- 數值粗平衡基準：1 費 ≈ 6 傷或 5 格擋；褻瀆卡超值約 30–50%（用 SAN 換強度）；vulnerable 記得是 ×1.5 floor。
- 每張新卡 name/desc 進翻譯表（en+zh_TW），嚴守克蘇魯氛圍用詞（參考既有卡文案風格）。

### 敵人（總計 9 = 8 一般 + boss；既有 4 隻不改）
- 新增 5 隻一般敵人。intent op 僅 `damage/san_damage/block/apply_status`（apply_status 必帶顯式 status，作用於敵人自身）。
- 難度帶（因 RunState 均勻抽敵，不能有離群值）：一般敵 max_hp 30–60、單次 damage 5–12、san_damage 2–4；至少 2 隻會用 block、至少 1 隻會自我強化（apply_status strength）。boss 不動。
- 每隻 name 進翻譯表（en+zh_TW）。schema 無 desc_key，不要發明。

### 測試配套
- 既有整合測試（victory/defeat seed）因資料變動需重調 seed/策略——重調後**必須重新實跑兩個既有變異證明它們還在守**：(a) SAN 規則 2 公式 p 釘 0 → 紅；(b) `_advanced_since_battle` 守衛拿掉 → 紅。附紅→綠輸出。
- 新增內容健全性測試（headless 可跑）：
  1. **全卡可打**：迴圈所有 32 張卡，各自注入手牌打出（能量給足），斷言 `{ok:true}` 且無 crash（白箱注入沿用既有 `_force_hand_to_contain` 手法）。
  2. **全敵可戰**：迴圈所有 9 隻敵人 setup + 連打 3 回合 end_turn，無 crash、狀態值不出現負數以外的異常。
  3. **組成斷言**：總卡數 32、各 type 數量、褻瀆 ≥6、starter 總數恰 10、madness starter 全 0。
  4. CardDB validate() 對真實資料零錯誤（既有測試，資料寫壞會自動抓）。

## 驗收標準（可執行）
1. `godot --headless --path . -s res://tests/run_tests.gd` 全綠（附輸出）。
2. `godot --headless --path . --quit-after 2` 無 script error。
3. 變異紅→綠實跑（各附紅綠輸出）：(i) `setup_run` 起始牌組改回「全非 madness 各 1」→ 組成斷言（starter 總數 10）紅；(ii) `starter_count` 驗證拿掉 → CardDB 對「starter_count: -1 或字串」的壞資料測試紅；(iii) 上面「測試配套」要求的兩個既有變異重驗。
4. 翻譯完整性走既有雙來源機制（新 key 自動被 validate 涵蓋，刪一列示範紅一次）。
5. 組成斷言逐項過（32/11/10/5/6、褻瀆 ≥6、starter=10）。

## 紀律
/tdd。變異驗證後 `git diff` 確認生產碼乾淨還原。資料檔改動大，commit 建議拆：schema+程式配套一個、卡池一個、敵人一個、測試重調一個（不強制，清楚即可）。

## 禁止事項
不碰美術/圖檔；不改既有 14 卡與 4 敵的數值與效果（僅可設 starter_count）；不改 relics；不動 battle_state.gd；不改 SAN 三規則行為；不 push；不動 dev/main；不碰 `.claude/wip.md`。

## 回報格式
done 時必附，缺一視同未完成：
1. commit hash 清單 + `git diff --stat dev..HEAD`
2. 變異紅→綠實際輸出（3 之 i/ii/iii）+ 全套綠輸出 + `--quit-after 2` 輸出
3. 驗收標準逐條對照 + 32 張卡一覽表（id/type/cost/san_cost/starter_count/一句效果）+ 9 敵一覽表（id/hp/pattern 摘要）
完成後**必須用 SendMessage 回 main（務必帶 summary 參數）**送出完整回報，不要只結束回合——只結束回合我收不到內容。
