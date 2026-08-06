# WIP — Sanity Toll（更新：2026-08-06 收斂點 #4，P2b 完成合入 dev）

> 新 session 從這份文件接手；Mike 喊「繼續」= 從「接手順序」第一條做起。共識見 `CLAUDE.md` + `docs/adr/`（0006 轉向）。

## 接手順序（依序做，別跳）

1. **P3 轉錄工人**：素材全在 dev——劇本 `docs/story/c-line-script.md`（25 事件雙語 + 機制標注 + 文末轉錄注意事項）、插圖 `assets/art/events/`（25 張，manifest-events.json 可重生）。brief 要點：劇本機械轉錄成 events.json/endings.json/strings.csv（轉錄規則在劇本檔頭）、接 art 欄位、`--import` 補 .import 全 commit、**reachability 窮舉重跑**（三結局預設開局可達、ending_calm 最短路徑預期 ≥6、洞見至少一處窮舉內可見——閾值要按新內容實測後定案寫死）、SAN 總帳對照劇本；沿用全部既有 brief 紀律（張力回報、變異逐規則、export_smoke）。ev_finale.grapple 是 S3 測試樁，P3 重寫時一併處理（data/README.md 有註記）。
2. **P3 關卡：Mike 玩《霧港》demo**（mac 打包：--export-pack 後中立目錄跑 export_smoke，再打真 build）→ 手感回饋 → 過了才進 P4（擴 A 規模）。

## 現況快照

- **dev HEAD `454112c`**：P2b 整包 `merge --no-ff` 落地（**未推 remote，推前問 Mike**）。全套測試在 dev 綠（569 PASS）。feature/meta-wiring、wt/ 分支、worktree 均已清理，無 agent 在跑。
- **P2b 完成內容**（七條整合債全收 + 兩輪 review 修正，16 commits）：validate_data/validate_translations 三模組拆分 + main_menu 三重啟動閘門（union 契約有 guard）；RunSettlement 結算掛鉤 + 輪迴畫面（技能樹/傳承庫）+ 開局 aggregate 套用 + peek/foresight；SaveStore 跨欄位違規修復 + **四個 save() 呼叫點的失敗路徑處理**（結算失敗不設防重複旗標可重試、UI 浮錯走翻譯 key、meta 記憶體回讀磁碟）；死 key 清理；排版守衛斷在內容葉節點。
- **Review chain 記錄**：全量 review 打回 2 MAJOR（★斷言 `String(int)` 執行期崩掉、全套照綠的假防護；存檔失敗路徑裸奔）→ 修正輪 F1-F6 → 複審抓 R1（equip/unequip 還原零覆蓋——觀察點被失敗覆寫遮住）/R2（恆真斷言）→ 補強輪 → 複驗放行（單獨變異各自紅、注入失效測試也會紅）。
- 美術 API 累計約 $3.2。

## P 波計畫（轉向後）

1. ~~P1 事件引擎 + 刪戰鬥~~ ✅
2. ~~P2a 局外成長核心邏輯~~ ✅　~~P2b 接線 + UI~~ ✅（2026-08-06 合入 dev，brief: p2b-meta-wiring + p2b-debt3-finish + p2b-fix-round ×2）
3. **P3 C 線內容**：轉錄（接手順序 1）→ **Mike 驗證 demo**（手感關卡，不過就回 P1/P3 調）。
4. **P4 擴 A 規模**（驗證過才動）：3 線／60~80 事件／6~8 結局 + 平衡。
5. **P5 商店重置 + 發佈**：文案改寫、新截圖、Coming Soon（≥2 週）、上傳、發售（目標 10 月初）。

## Mike 待辦

- [ ] 等 Valve 審核信，過了通知大腦建 App/AppID（不受轉向影響）
- [ ] DeeVid 自行取消訂閱

## 流程備忘（給接手的大腦）

- **新開 worktree 首次要 `godot --headless --path . --import` 建快取**（約 1-2 分鐘），否則 headless 測試因 class_name 全域符號表沒建立而假性 Parse Error。
- 驗收必親跑測試 + 自己做變異抽查（**抽工人沒做過的**——本輪 union 契約與 R1 兩個缺口都是這樣抓到的）；派任何子代理都帶「SendMessage 回 main（帶 summary），idle 不算回報」句式。
- 變異還原一律 cp 備份法，禁 `git checkout --`（會洗掉同檔未 commit 改動）；每發變異先印出套用後片段證明「真的套上了」再看紅綠。
- brief 模板教訓清單見 `~/.claude/skills/brief/SKILL.md`；本輪新增一條：**UI 失敗態若用「覆寫該列文字」呈現，該列不能同時當狀態還原的觀察點**，斷言挑不被覆寫的鄰居。
- `_ready()` 內播音效必須走 sfx.gd 的 deferred 路徑（勿回退成同步 add_child）。
- **低優先 backlog**：
  - **M2**：測試 harness 偵測不到測試中途 SCRIPT ERROR（★斷言崩掉全套照綠的結構性成因）+ **N6** 測試輸出 10 次 null-tree 噪音清理（M2 掃 stderr 的前置）。Mike 裁定 P2b 合完再議——動測試跑法約定前先討論。
  - **N4**：SaveData 型別重構（`src/data/json_array_loader.gd:23` 註解引用的 backlog 正式記錄在此）。
  - N7 真實資料格式符測試目前恆真不算覆蓋、N8 `tr(key) % value` 無格式符簽章防護——P3 灌文案時一併考慮。
  - imgen 測試三洞、style-calibration.md 改寫、capture_screens.gd 被打進 pck（exclude_filter 排除）。

## 時程

C 線 MVP（P3 剩轉錄）→ Mike 驗證 → A 規模 1~2 週（P4）→ Coming Soon ≥2 週 → 發售目標 10 月初。
