# WIP — Sanity Toll（更新：2026-08-05 P1+P2a 完成）

> 新 session 從這份文件接手。共識見 `CLAUDE.md`（已改寫為轉向後定義）+ `docs/adr/`（0006 是轉向決策，取代 0002/0005）。

## 現況快照

- **dev HEAD：P1+P2a 雙 merge + 殘酷條款/收尾 commit**（未推，推前問 Mike），working tree 乾淨，全套測試綠（300+ 條，含 meta 四模組）。
- **P1 事件引擎完成**（四輪 review：BLOCKER 匯出版閘門 + grapple 捷徑等全數修畢）：EventDB（validate_data/validate_translations 拆分）+ EventState（gating/effects/強制轉場/呼叫矩陣）+ 事件/結局場景 + 5 佔位事件（三結局從預設開局可達，reachability 窮舉守護含最短路徑 ≥4）。戰鬥系統已刪除。
- **P2a 局外成長核心完成**（三輪 review）：SaveStore（原子寫/損壞隔離/源碼文字守護）+ MemoryTree 12 節點 + HeirloomVault 3 件 + 記憶點公式。
- **新工具**：`tools/export_smoke.gd`——匯出 pck 煙霧驗證含環境自證哨兵（防 CWD 污染假綠），**P5 上傳前必跑**；用法見檔頭。
- Mike 已裁定：強制轉場優先於宣告結局（殘酷保留，已入 CLAUDE.md）；技能樹經濟與 SAN 稀釋兩題暫按大腦建議（樹照完整版定價、SAN 數值延到 P4 用數據調）。

## P 波計畫（轉向後）

1. ~~P1 事件引擎 + 刪戰鬥~~ ✅ 完成（brief: p1-event-engine + -fix）：EventDB（data/events.json schema：id/art/text_key/choices[{text_key, requires{san_min/san_max/item/flag}, effects{hp/san/item/flag/goto}}]）+ EventState 純邏輯（資源/旗標/事件鏈推進/結局判定/RNG 注入）+ 事件卡 UI 場景（大圖 + 文字 + 選項鈕）+ 刪除 battle/run 舊系統與測試。佔位 5 個測試事件。
2. ~~P2a 局外成長核心邏輯~~ ✅ 完成（brief: p2a-meta-core）。**P2b 接線 + UI（下一步，brief 待寫）**，reviewer 清單七條照收：(1) SaveStore.load() 跨欄位違規改可修復（丟違規 equipped 項保進度，勿全損）；(2) P1 結局 id `death`→`ending_death` 對齊 + 刪 heirloom_vault.gd:162 的 death 逃生門；(3) MemoryTree/HeirloomVault.validate() 接啟動閘門（比照 main_menu 的 validate_data）；(4) translation_check 與 event_db 抽共用 + meta 側補格式符檢查；(5) loader 重複/SaveData 型別重構判斷題；(6) EventState 結算掛鉤（run 結束→記憶點/傳承品→存檔）+ 技能樹/傳承庫/成就頁 UI + 開局套用 aggregate 效果；(7) ev_finale.grapple 是 S3 測試樁（被 accept 支配是已知，P3 重寫時處理）。
3. **P3 C 線內容**：線骨架（給 Mike 審）→ 25 事件雙語文案 + 事件插圖批次（imgen）→ **Mike 驗證 demo**（手感關卡，不過就回 P1/P3 調）。
4. **P4 擴 A 規模**（驗證過才動）：3 線／60~80 事件／6~8 結局 + 平衡。
5. **P5 商店重置 + 發佈**：文案改寫、新截圖、Coming Soon（≥2 週）、上傳、發售（目標 10 月初）。

## Mike 待辦

- [ ] 等 Valve 審核信，過了通知大腦建 App/AppID（不受轉向影響）
- [ ] DeeVid 自行取消訂閱

## 流程備忘（給接手的大腦）

- 驗收必親跑測試 + 自己做變異抽查；reviewer/worker prompt 回報段必帶「SendMessage 回 main（帶 summary）」句式。
- brief 模板（`~/.claude/skills/brief/SKILL.md`）已累積多條本專案教訓：變異逐規則列全、規格欄位先對照真實 schema、禁止事項互斥檢查、狀態機列重複/亂序呼叫矩陣、UI 排版斷言（combined_minimum_size ≤ viewport 要斷在葉節點——頂層 Container 在裸 harness 恆 0）、存在性檢查用執行期同判準（ResourceLoader 非 FileAccess）。
- `_ready()` 內播音效必須走 sfx.gd 的 deferred 路徑（已修好，勿回退成同步 add_child）。
- 低優先 backlog：imgen 測試三洞、style-calibration.md 改寫、capture_screens.gd 被打進 pck（exclude_filter 排除）。

## 時程

C 線 MVP 約 1~1.5 週（P1–P3）→ Mike 驗證 → A 規模 1~2 週（P4）→ Coming Soon ≥2 週 → 發售目標 10 月初。
