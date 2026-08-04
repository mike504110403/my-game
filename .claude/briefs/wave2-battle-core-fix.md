# Brief: Wave 2 修正輪 — review 打回項（feature/battle-core 續作）

## 目標
修復 code review 的 3 個 MAJOR 與可低成本處理的 MINOR。直接在既有 `feature/battle-core` 分支上加 commit（基準 `74f5217`），不 rebase。

## 範圍
可動：`src/battle/battle_state.gd`、`scenes/battle.gd`、`scenes/battle.tscn`、`tests/battle_state_tests.gd`、`data/cards.json`、`data/enemies.json`（**僅限本 brief 指定的三筆 apply_status 回填**）、`translations/strings.csv`（僅限刪 `ui.battle.placeholder` 列；改後重跑 `godot --headless --path . --import` 並一起 commit）、`src/data/card_db.gd`（僅限：從 `UI_TRANSLATION_KEYS` 刪 `ui.battle.placeholder`；以及**若且唯若** validate() 會拒絕 effects 裡多出的 `status` 欄位，才允許最小修改放行 optional string `status`）。
不碰：其他一切，特別是 `tests/run_tests.gd` 接線、`tools/`、`docs/`、`scenes/main_menu.*`、`project.godot`、`.claude/`。

## Seam（測試邊界）
與原 brief 相同：`setup / play_card / end_turn` + 查詢方法。既有白箱手段 `_force_hand_to_contain` 可沿用（付文件註解）。測試入口不變：`godot --headless --path . -s res://tests/run_tests.gd` 末行 `ALL TESTS PASSED`。

## 修正項（照此實作）

### MAJOR
1. **apply_status 改顯式 status（大腦已決策，不要另做設計）**：
   - `_resolve_status_name` 刪掉 target 推論——effect 沒有 `status` 欄位或值不在白名單（strength/vulnerable）→ `setup()` 掃描進錯誤清單（不 crash）。
   - 資料回填三筆（各加 `"status"` key，其餘欄位不動）：`cards.json` `iron_will` → `"strength"`；`cards.json` `creeping_dread` → `"vulnerable"`（卡面語意是負面恐懼，self+vulnerable 才對，原推論會變成增益是 bug）；`enemies.json` `cultist` 的 apply_status 意圖 → `"strength"`。
   - 新測試 a：構造缺 `status` 的 apply_status 資料走 `setup()` 掃描要進錯誤清單（現在真實 schema 也觸發得到，不再只靠捏造 key）。
   - 新測試 b：白箱注入 `creeping_dread` 入手牌打出（真實卡、真實資料路徑）→ 玩家獲 vulnerable → 下次敵方攻擊傷害 = `floor(原值 × 1.5)`，斷言實際 hp 損失。
2. **damage 自傷走 block 吸收**：`target == self` 分支改為與敵方分支相同的「先扣 block 再扣 hp」流程。新測試：白箱注入 `paranoid_delusion`（真實自傷卡），玩家先堆 block 再打出，斷言 block 吸收、hp 少扣。
3. **補「回合結束棄全部手牌」測試**：end_turn 前記手牌 id，end_turn 後斷言原手牌 id 全數不在新手牌（或 discard 增量 ≥ 原手牌數）。必須在「刪掉 `_discard.append_array(_hand)` + `_hand.clear()` 兩行」的變異下變紅（reviewer 實測現有 88 條在此變異下全綠）。

### MINOR（防禦與一致性）
4. 非 dict 的 intent step：`_scan_enemy_statuses` 掃到直接進錯誤清單，`setup()` 就擋掉（信任邊界：不得 crash）。
5. `setup()` 開頭檢查 `rng == null` → 進錯誤清單 return。
6. `play_card` 遇未知卡 id：該牌移入棄牌堆再回 `{ok:false, reason:"unknown_card"}`，不留死牌。
7. `_update_outcome` 加註解明訂「同時 ≤0 判玩家勝」。
8. `_apply_player_damage` 改名 `_resolve_card_damage`（消除「對玩家造成傷害」的誤讀）。
9. typed 補洞：`_shuffle(arr: Array[String])`、`var tmp: String`。

### MINOR（scenes/battle.gd）
10. 字串字面量改用 `BattleState.OUTCOME_*` / `OP_*` 常數。
11. 重建手牌先 `remove_child` 再 `queue_free`。
12. 敵人 max_hp 在 `_ready` 撈一次快取，`_refresh` 不再每次回 CardDB（不改 seam）。
13. `setup()` 失敗不再死局：push_error 之外，顯示錯誤（可用 outcome label）並顯示返回選單鍵。
14. 死 key 清理：`ui.battle.placeholder` 從 `strings.csv` 與 `UI_TRANSLATION_KEYS` 移除，重跑 `--import`。

### 明確不做（大腦已決策延後，不要順手做）
- 傷害結算/san_damage 重複碼抽共用、`Combatant` 型別收斂（Wave 3 多敵人重構一起做）。
- heal / 白名單白箱測試改寫。

## 驗收標準（可執行）
1. `godot --headless --path . -s res://tests/run_tests.gd` 全綠（附輸出）。
2. `godot --headless --path . --quit-after 2` 無 script error。
3. 變異紅→綠實跑（各附紅與綠輸出）：(i) 拿掉 status 白名單掃描（或恢復 target 推論）→ 測試 1a 紅；(ii) 拿掉 vulnerable 倍率 → 測試 1b 紅；(iii) 自傷改回無視 block → 測試 2 紅；(iv) 刪掉 end_turn 棄手牌兩行 → 測試 3 紅。
4. 回填後 `CardDB.validate()` 對真實資料仍無錯誤（既有測試守著）。
5. 全部改動一個 commit（或少數幾個），`git diff --stat` 與本 brief 範圍相符。

## 紀律
/tdd（紅過再綠）。變異驗證在工作樹上做完必須乾淨還原（`git diff` 確認生產碼無殘留）。

## 禁止事項
不 rebase、不 squash 既有 commit；不 push；不動 dev/main；不做「明確不做」清單內的重構；不新增翻譯 key；不碰 `.claude/wip.md`。

## 回報格式
done 時必附，缺一視同未完成：
1. commit hash + `git diff --stat 74f5217..HEAD`
2. 四組變異紅→綠實際輸出 + 全套測試綠輸出 + `--quit-after 2` 輸出
3. 修正項 1–14 逐條對照：達成 / 未達成＋原因
完成後**必須用 SendMessage 回 main（務必帶 summary 參數）**送出完整回報，不要只結束回合——只結束回合我收不到內容。
