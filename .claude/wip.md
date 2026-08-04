# WIP — Sanity Toll（更新：2026-08-04 Wave 2 完成）

> 新 session 從這份文件接手。共識與決策見 `CLAUDE.md` + `docs/adr/`（引擎/骨架/美術管線/SAN 四份）。

## 現況快照

- **dev HEAD：`9951d41`**（Wave 2 merge），working tree 乾淨。測試我親驗全綠：`godot --headless --path . -s res://tests/run_tests.gd`（ALL TESTS PASSED，CardDB + BattleState 共 90+ 條）、imgen `python3 -m unittest discover tools/imgen`（63 OK，未動）。
- 進度：**5 波完成 2**。下一波 Wave 3。
- `feature/battle-core` 已 merge 但**尚未刪**（規矩：dev 推上 remote 後才刪；推 dev 前必問 Mike）。
- Godot 4.7.1 已裝（`/opt/homebrew/bin/godot`）。Gemini key 在 `~/.config/gemini/api-key`（600）。API 已花約 $0.36。

## 已完成

1. **Wave 1（雙件皆 merge 進 dev）**
   - Godot 骨架（merge `730493f`，三輪 review）：CardDB autoload（get_card/get_enemy/all_cards/all_enemies/validate/reload，回傳深拷貝）、14 張佔位卡 + 3 敵人、翻譯雙來源驗證（**CSV 是真理來源**，改 CSV 不重 import 測試會抓 stale）、37 條 headless 測試。
   - imgen 管線（merge `25eb470`，兩輪 review）：`tools/imgen/generate.py`，manifest 驅動、路徑 containment（out/reference 都限 manifest 目錄內）、參考圖鎖風格、63 條測試。
2. **Wave 2 戰鬥核心（merge `9951d41`，1 次驗收退件 + 3 輪 review）**：`src/battle/battle_state.gd`（RefCounted 純邏輯、RNG 注入、seam = setup/play_card/end_turn + 查詢）+ `scenes/battle.*` 最小 UI。七個 effect op、SAN 規則 1&3、block/strength/vulnerable、勝敗判定。重要決策：**apply_status 一律顯式 `status` 欄位**（無推論；缺欄位或白名單外 → setup 錯誤；三筆資料已回填，creeping_dread=vulnerable）；自傷走 block 吸收、不吃 vulnerable/strength（註解已釘）；平手判玩家勝。
3. **風格校準（原 Wave 4 前置，提前完成）**：錨點定案 `docs/art/style-anchor.png`（Mike 選 d）；4 主題掛參考圖驗證通過，量產可行性已證。**DeeVid 全面退場**（Mike 決定，見 ADR 0003），美術一律大腦直接跑 Gemini API。
4. Steamworks 帳號 **已送件（8/4）**，審核 1–3 工作天。

## 波次計畫（剩餘）

3. **Wave 3 Run 結構（下一步，brief 待寫）**：節點地圖（或線性遭遇串）、戰後獎勵三選一（含 SAN 規則 2：低 SAN 混瘋狂卡入獎勵池）、遺物極簡版、Boss、死亡/勝利結算回主選單。**同波順帶的既排定重構**：傷害結算/san_damage 重複碼抽共用 + `Combatant` 型別收斂（多敵人前置）、`_scan_card_statuses` 對非 dict 條目與敵人側不對稱、棄手牌測試「id 全消失」斷言依賴牌組無重複卡（出現重複卡時會偽紅，改用 discard 增量斷言）、敵方 intent `block` op 目前 no-op（deep_one 第三步空轉，Wave 3 決定支援或改資料）。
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
