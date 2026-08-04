# WIP — Sanity Toll（更新：2026-08-04 Wave 3 完成）

> 新 session 從這份文件接手。共識與決策見 `CLAUDE.md` + `docs/adr/`（引擎/骨架/美術管線/SAN 四份）。

## 現況快照

- **dev HEAD：`6352bd6`**（Wave 3 merge），working tree 乾淨。測試我親驗全綠：`godot --headless --path . -s res://tests/run_tests.gd`（ALL TESTS PASSED，253 條斷言）、imgen `python3 -m unittest discover tools/imgen`（63 OK，未動）。
- 進度：**5 波完成 3**。下一波 Wave 4（內容 + 全量美術）。
- `feature/run-structure` 已 merge 但**尚未刪**（規矩：dev 推上 remote 後才刪；推 dev 前必問 Mike。origin/dev 停在 37e90de，落後 Wave 3 整波）。
- Godot 4.7.1 已裝（`/opt/homebrew/bin/godot`）。Gemini key 在 `~/.config/gemini/api-key`（600）。API 已花約 $0.36。

## 已完成

1. **Wave 1（雙件皆 merge 進 dev）**
   - Godot 骨架（merge `730493f`，三輪 review）：CardDB autoload（get_card/get_enemy/all_cards/all_enemies/validate/reload，回傳深拷貝）、14 張佔位卡 + 3 敵人、翻譯雙來源驗證（**CSV 是真理來源**，改 CSV 不重 import 測試會抓 stale）、37 條 headless 測試。
   - imgen 管線（merge `25eb470`，兩輪 review）：`tools/imgen/generate.py`，manifest 驅動、路徑 containment（out/reference 都限 manifest 目錄內）、參考圖鎖風格、63 條測試。
2. **Wave 2 戰鬥核心（merge `9951d41`，1 次驗收退件 + 3 輪 review）**：`src/battle/battle_state.gd`（RefCounted 純邏輯、RNG 注入、seam = setup/play_card/end_turn + 查詢）+ `scenes/battle.*` 最小 UI。七個 effect op、SAN 規則 1&3、block/strength/vulnerable、勝敗判定。重要決策：**apply_status 一律顯式 `status` 欄位**（無推論；缺欄位或白名單外 → setup 錯誤；三筆資料已回填，creeping_dread=vulnerable）；自傷走 block 吸收、不吃 vulnerable/strength（註解已釘）；平手判玩家勝。
3. **Wave 3 Run 結構（merge `6352bd6`，1 輪 review 打回 + 複審 PASS）**：ADR 0005 線性 9 場（8 一般 + boss `abyssal_high_priest`）。`src/run/run_state.gd` 純邏輯 RunState（begin_battle/settle_battle/choose_reward/advance 狀態機含防重入）、SAN 規則 2（p=(50-san)/50*0.5 每槽混瘋狂卡）、4 遺物（relics.json，第 3/6 場發放；censer 取得當場不回 SAN 次場起算——已釘註解）、獎勵/結算場景。Phase 0 重構：Combatant 收斂、敵方 block/apply_status intent 生效（敵 block 每次行動歸零）、setup config 注入（deck/start_hp/start_san/max_hp/start_strength/first_turn_bonus_energy，鍵與值都驗）。
4. **風格校準（原 Wave 4 前置，提前完成）**：錨點定案 `docs/art/style-anchor.png`（Mike 選 d）；4 主題掛參考圖驗證通過，量產可行性已證。**DeeVid 全面退場**（Mike 決定，見 ADR 0003），美術一律大腦直接跑 Gemini API。
5. Steamworks 帳號 **已送件（8/4）**，審核 1–3 工作天。

## 波次計畫（剩餘）

4. **Wave 4 內容 + 全量美術（下一步，brief 待寫）**：卡牌 14→30–40 張、敵人 4→8–10、平衡粗調（整合測試 seed 可能要調）；美術 manifest 放 repo 根或 assets/（**containment：out 必須在 manifest 目錄下**），全卡圖/敵人/背景/UI 批次生成，掛 `docs/art/style-anchor.png` 當參考圖，大腦親自跑 `tools/imgen/generate.py`。注意：新卡 apply_status 一律要顯式 `status` 欄位；新敵人 intent 可用 damage/san_damage/block/apply_status。
   **4a 進行中補記（2026-08-05）**：4a 首輪 review 打回 5 MAJOR，修正輪（wave4-content-fill-fix brief）處理中。**Mike 已核准排「既有卡重平衡」**：修正輪複審過後、merge 前，在同一條 feature/content-fill 上做——對象 rite_of_blood（+133% SAN 溢價）、eldritch_pact（2費換2能量淨0卻3SAN）等 reviewer 點名的既有卡，目標數值以修正輪的 100-seed 勝率探針 + 支配重掃結果為依據，重平衡後跑同一探針對照。
   低優先掛帳（Wave 4 或之後順帶）：reward.gd 兩個 handler 重複碼抽 `_resolve_reward(index)`、`_card_db()` 三處重複再抽共用、reward/settlement 場景視覺層次、CardDB 資料路徑注入 seam（starter_count 呼叫點守護用）、creeping_dread 之外既有卡文案巡檢。
4. **Wave 4 內容 + 全量美術**：卡牌擴到 30–40 張、敵人 8–10、平衡粗調；美術 manifest 放 repo 根或 assets/（**containment 限制：out 必須在 manifest 目錄下**），全卡圖/敵人/背景/UI 批次生成，掛 `docs/art/style-anchor.png` 當參考圖。
5. **Wave 5 發佈**：音效（CC0）、匯出 Win/Linux、Steam App 建置、商店頁素材（capsule 各尺寸用錨點風格 + 字體排字，**AI 不生字**）、AI disclosure、上傳審核、Coming Soon ≥2 週後發售。

## Mike 待辦

- [ ] 等 Valve 審核信（約 8/5–8/7），過了通知大腦建 App/AppID
- [ ] DeeVid 自行取消訂閱（與專案無關的個人止損）

## 流程備忘（給接手的大腦）

- 驗收必親跑測試 + 自己做變異抽查（本輪 3 次退件都是 reviewer 變異測試抓到的，綠路徑驗收不夠）。
- Reviewer/worker prompt 回報段唯一合法句式：「完成後必須用 SendMessage 回 main（務必帶 summary 參數），不要只結束回合」。
- brief 模板已更新（`~/.claude/skills/brief/SKILL.md`）：變異證明要枚舉全部消費者/同類方法；外部輸入要標信任邊界。
- Wave 1 的 feature 分支與 agent worktree 已全數清除（2026-08-04 Mike 指示），現存分支只有 `dev` 與 `main`。`dev` 尚未推 remote（推之前必問 Mike）。
- 低優先 backlog：imgen 測試強度三洞（原子寫入 / validate=True / redirect 接線未驗裝進 opener）、manifest 非字串欄位噴 traceback、`docs/art/style-calibration.md` 還是 DeeVid 版要改寫成 Gemini 管線版。

## 時程

Steam 硬性序列（帳號審核→商店頁審核→Coming Soon 2 週）8/4 已啟動。開發側 Wave 2–5 估 2–3 週，發售最快約 9 月初，瓶頸在 Steam 規定不在開發。
