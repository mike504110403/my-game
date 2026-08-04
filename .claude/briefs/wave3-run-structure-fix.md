# Brief: Wave 3 修正輪 — review 打回項（feature/run-structure 續作）

## 目標
修復 review 的 2 MAJOR（advance 防重入、reward.gd 忽略回傳值）與低成本 MINOR。直接在 `feature/run-structure`（HEAD `289c132`）加 commit，不 rebase。

## 範圍
可動：`src/run/run_state.gd`、`src/battle/battle_state.gd`（僅修正項 5 的 config 值驗證與修正項 7 的 madness 常數）、`scenes/reward.gd`、`scenes/battle.gd`（僅修正項 4 的 settle 契約消費端）、`tests/**`。
不碰：其他一切（含 data/、translations/、.tscn、card_db.gd、tools/、docs/、.claude/）。

## Seam（測試邊界）
與 Wave 3 brief 相同（RunState / BattleState 公開介面）。測試入口不變：`godot --headless --path . -s res://tests/run_tests.gd` 末行 `ALL TESTS PASSED`（現 233 條斷言）。

## 修正項（照此實作；規則互斥或與現實不符 → 停下用 SendMessage 回 main 回報，不得自行取捨）

### MAJOR
1. **advance() 防重入**（run_state.gd:250-263）：加 `_advanced_since_battle` 旗標（begin_battle 清掉、advance 設起，已設再呼叫 → last_errors 記錯誤且 index 不動）；advance 開頭硬擋 `_encounter_index >= TOTAL_ENCOUNTERS`（第 9 場後不得再前進）。新測試：(a) settle+choose 後連呼叫 advance 兩次，第二次被拒、encounter_index 不變；(b) 硬推到第 9 場後 advance 被拒、`is_boss_encounter()` 仍 true。
2. **reward.gd 尊重回傳值 + 防重入**（reward.gd:35-42,66-68）：加 `var _advancing := false` 早退；`choose_reward()` 回 `ok:false` 時不 advance、push_error 留在原畫面；`RunState.active` null 早退回主選單（比照 settlement.gd）。

### MINOR
3. settle_battle 回傳的 rewards 外層 Array 拷貝：`rewards.duplicate()`（卡 dict 已深拷貝，補外層）。新測試：呼叫端 remove_at 回傳陣列，`choose_reward` 索引對應不受影響。
4. settle_battle 成功也回 `ok:true`；battle.gd 檢查 `settle.get("ok")` 後才轉場，被拒時 push_error 不進獎勵畫面。
5. BattleState config 值驗證（對稱 unknown-key 的信任邊界）：`deck` 非 Array 或空 Array → setup 錯誤（**不得靜默退回預設牌組**）；`max_hp <= 0`、`start_hp <= 0`、`start_hp > max_hp`、`start_san < 0`、負的 `start_strength`/`first_turn_bonus_energy` → setup 錯誤。各配一條測試。
6. RewardScreen static 欄位在 `_go_to_next_encounter()` 清成 `[]` / `""`。
7. madness 字串統一：battle_state.gd:160 的 `"madness"` 字面量改用常數（BattleState 自定同名常數即可，不跨檔依賴 RunState）。
8. 測試強化：整合測試牌組斷言改「迴圈前存 starting_size、斷言 > starting_size」（現在寫死 11，cards.json 加卡就變假防護）；整合測試迴圈加 `if battle == null or battle.outcome() != "victory": break` 讓種子失效時乾淨紅而非 null 解參考崩潰。

### 明確不做（大腦已裁定，不要順手做）
- boss desc_key：brief 原文有誤（enemy schema 無此欄位），不補欄位、不改 code。
- censer 在第 3/6 場當場不回 SAN：維持現行為（取得當場不生效，次場起算），在 `_grant_random_relic` 呼叫點加一行註解釘死此設計即可。
- `_card_db()` 兩份重複實作：暫留，第三個持有者出現再抽。

## 驗收標準（可執行）
1. `godot --headless --path . -s res://tests/run_tests.gd` 全綠（附輸出）。
2. `godot --headless --path . --quit-after 2` 無 script error。
3. 變異紅→綠實跑（各附紅與綠輸出）：(i) 拿掉 `_advanced_since_battle` 守衛 → 連續 advance 測試紅；(ii) 拿掉 encounter 上限硬擋 → 第 9 場後 advance 測試紅；(iii) rewards 外層改回不拷貝 → 索引不受影響測試紅；(iv) deck 空陣列改回靜默接受 → config 值驗證測試紅。
4. 修正項 1–8 逐條對照。

## 紀律
/tdd。變異驗證後 `git diff` 確認生產碼乾淨還原。

## 禁止事項
不 rebase/squash；不 push；不動 dev/main；不改 .tscn；不新增翻譯 key；不做「明確不做」清單內項目；不碰 `.claude/wip.md`。

## 回報格式
done 時必附，缺一視同未完成：
1. commit hash + `git diff --stat 289c132..HEAD`
2. 四組變異紅→綠實際輸出 + 全套綠輸出 + `--quit-after 2` 輸出
3. 修正項 1–8 逐條對照
完成後**必須用 SendMessage 回 main（務必帶 summary 參數）**送出完整回報，不要只結束回合——只結束回合我收不到內容。
