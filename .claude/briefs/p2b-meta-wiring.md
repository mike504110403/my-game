# Brief: P2b — 局外成長接線 + UI（feature/meta-wiring）

## 目標
把 P2a 的三模組接進遊戲循環：run 結束結算（記憶點/傳承品/存檔）、開局套用成長效果（含引擎兩個新能力：洞見常開、預視）、輪迴畫面 UI（技能樹/傳承庫）。同波收掉 P1/P2a 整合債七條（wip「P2b 接線」清單）。

## 範圍
可動：`src/meta/**`、`src/events/event_state.gd`（僅新增 config 鍵與 peek，不改既有規則語意）、`src/data/event_db.gd` 與 `src/data/translation_check.gd`（共用抽取）、`data/events.json`/`endings.json`（僅 id 更名）、`data/heirlooms.json`（僅 source_ending 對齊確認）、`scenes/**`（main_menu 接線、ending 結算顯示、新 meta.tscn/gd）、`tests/**`、`translations/strings.csv`（新 key；改後 --import 並 commit .translation）、`project.godot`（僅在需要註冊新 autoload 時——盡量不要，SaveStore 可由場景持有）。

## 整合債（wip 七條，逐條做）
1. `SaveStore.load()` 跨欄位違規（equipped 含未持有/重複）改**可修復**：丟棄違規 equipped 項、其餘照常載入（結構性損壞仍全損隔離）。配測試：混一個殘留 id 的存檔 → memory_points/purchased 保留、違規項被剔除。
2. **結局 id 更名 `death` → `ending_death`**：endings.json、events.json 引用、EventState 常數、全部測試與 reachability 斷言同步；grep 零殘留為驗收。更名後**刪** `heirloom_vault.gd` 的 `and source != "death"` 逃生門，validator 恢復窮盡（配變異：source 寫裸 `death` → validate 紅）。
3. main_menu 啟動閘門擴為三重：`EventDB.validate_data()` + `MemoryTree.validate()` + `HeirloomVault.validate()`（後兩者資料在 pck 內，無 CSV 依賴——沿用 export_smoke 驗證）。
4. translation check 抽共用（`src/data/translation_check.gd` 之類）：event_db 與 meta 兩 loader 都用它；meta 側補上格式符檢查（P2a 缺的）；`class_name` 與檔名對齊。
5. 兩個 meta loader 的 `_load/_load_json_array/_is_int_value` 重複抽共用 JSON 陣列載入器；SaveData 型別重構**不做**（記 backlog）。
6. **結算掛鉤 + 開局套用**（本波主體，見下）。
7. `ev_finale.grapple` 測試樁不動（P3 處理），僅在 events.json 同目錄補一個 `data/README.md` 註明（JSON 不能註解）。

## 規格（照做；互斥/與現實不符 → 停下 SendMessage 回報）

### 結算（`src/meta/run_settlement.gd`，純邏輯）
- `settle(encounter_count:int, ending_id:String, save:Dictionary) -> Dictionary`：查 EventDB 拿 tone → `MemoryPoints.points_for_run` → 加進 save.memory_points → `HeirloomVault.grant_for_ending` → `runs_completed += 1` → 回 `{points_earned, new_heirlooms}`。**不負責寫檔**（呼叫端存）。
- ending.gd：進結局畫面時執行結算一次 + `SaveStore.save()`，畫面顯示「殘存記憶 +N」與新傳承品（tr()）。**防重複結算**：呼叫矩陣——同一結局畫面 _ready 重入/back 再進不得重算（用旗標或 EventState.active 清空時機守住，寫測試）。
- EventState 無 active 或 outcome 為空（直開場景）→ 不結算不崩，照既有防禦模式回主選單。

### 開局套用（main_menu）
- 開跑前：`SaveStore.load()` → `MemoryTree.aggregate_effects` + `HeirloomVault.aggregate_equipped` → 組 config：`max_hp = 70 + bonus`、`start_hp = max_hp`、`max_san = 50 + bonus`、`start_san = max_san + start_san_bonus（可負，下限 1）`、`start_items = [start_item...]`、`insight_always`、`foresight_charges`。
- EventState 新 config 鍵（值驗證比照既有紀律）：`insight_always: bool`（true 時 san_max gate 不隱藏選項——只影響可見性，其餘語意不變）、`foresight_charges: int ≥0`。
- EventState 新方法 `peek(choice_index) -> Dictionary`：對 visible+enabled 的選項回傳 effects 摘要深拷貝（hp/san/道具/旗標增減與轉場類型，**不含**轉場目標 id——預視是「感覺到代價」不是攻略）；成功扣 1 charge；charges 0／index 非法／不可選 → `{ok:false, reason}` 不扣。呼叫矩陣：0 charge 再 peek、同選項重複 peek（各扣各的）、run 結束後 peek 拒絕。
- event.tscn：每個可選選項旁加「預視」小鈕（剩餘 charges 顯示；0 或不可用時隱藏），按下顯示摘要（tr()，格式 key）。

### 輪迴畫面（`scenes/meta.tscn/gd`）
- main_menu 加「輪迴」鈕進入。顯示：殘存記憶點數、runs_completed；技能樹 12 節點清單（名稱/敘述/花費/狀態：已購/可購/鎖定，購買鈕走 `MemoryTree.buy` 並即時存檔）；傳承庫（3 件：未獲得顯示剪影名「???」、已獲得顯示名稱敘述 + 裝備 toggle，slots = 1 + item_slot 效果，超裝走 `can_equip` 拒絕並顯示原因）。返回鈕。
- 全部字串 tr()（新 key en+zh_TW + UI_TRANSLATION_KEYS）。排版守護斷在葉節點（教訓已釘）；TextureRect（若用）一律 EXPAND_IGNORE_SIZE。UI 防重入比照 reward.gd 教訓（連點購買/裝備不得重複生效——邏輯層已擋，UI 加 disabled 即可）。

## 驗收標準（可執行）
1. 全套測試綠（附輸出）。2. `--quit-after 2` 無 error。3. **export_smoke 通過**（重匯 pck 中立目錄實跑附輸出——三重閘門不得破壞匯出版）。
4. **變異必紅——逐規則列全**，實跑示範 3 組（★）附紅→綠，其餘表列逐一實測：
   - ★ 結算寫入：ending.gd 拿掉 SaveStore.save() → 「結算後重載存檔 points 增加」測試紅
   - ★ 開局套用：main_menu 拿掉 aggregate → 「已購 body_1 後開局 max_hp=75」測試紅
   - ★ insight_always：拿掉該 config 生效 → 「低 SAN 才可見的選項在 insight_always 下高 SAN 也可見」測試紅
   - 其餘：peek 扣 charge/0 charge 拒絕/摘要不含目標 id/深拷貝；防重複結算；grant 用新 id ending_death 生效；id 更名 grep 零殘留；逃生門刪除後裸 death 進 validate 紅；load 可修復路徑（違規剔除+進度保留）；三重閘門各自壞資料被擋；共用 translation check 後兩側原有紅測試仍紅（抽取無行為變更——抽取前後各跑一次既有翻譯變異）；meta 格式符檢查（meta key 塞 %d 不對稱 → 紅）；start_san_bonus 下限 1；技能樹購買後即時存檔（重載可見）
5. 呼叫矩陣逐條測過（peek/結算重入/裝備連點）。
6. 回報必附「規則張力與偏離清單」（無則寫無）。

## 紀律
/tdd。從 dev HEAD（0ee121b）切 `feature/meta-wiring`。單工人主 repo 直做。變異驗證後乾淨還原。存檔測試沿用路徑注入，不污染真存檔。

## 禁止事項
不改 EventState 既有 gating/effects/強制轉場語意；不動技能樹/傳承品數值；不重寫佔位事件內容（P3）；不做 SaveData 型別重構；不 push；不動 dev/main；不碰 wip.md。

## 回報格式
done 必附：commit 清單 + `git diff --stat dev..HEAD`、3★ 紅→綠輸出 + 其餘表列（標明已實測）、export_smoke 實跑輸出、整合債七條逐項對照、驗收逐條對照、張力與偏離清單。
完成後**必須用 SendMessage 回 main（務必帶 summary 參數）主動送出完整報告**——idle 通知不算回報；未獲回應就重送並標明重送。
