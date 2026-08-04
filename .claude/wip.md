# WIP — Sanity Toll（更新：2026-08-04 收斂點）

> 新 session 從這份文件接手。共識與決策見 `CLAUDE.md` + `docs/adr/`（引擎/骨架/美術管線/SAN 四份）。

## 現況快照

- **dev HEAD：`b7d1ae4`**，working tree 乾淨。兩套測試在此 commit 我親驗全綠：`godot --headless --path . -s res://tests/run_tests.gd`（ALL TESTS PASSED）、`python3 -m unittest discover tools/imgen`（63 OK）。
- 進度：**5 波完成 1**；Wave 2 已寫好 brief 但工人在動工前被收掉（收斂），**未產生任何變更，直接重派即可**。
- Godot 4.7.1 已裝（`/opt/homebrew/bin/godot`）。Gemini key 在 `~/.config/gemini/api-key`（600）。API 已花約 $0.36。

## 已完成

1. **Wave 1（雙件皆 merge 進 dev）**
   - Godot 骨架（merge `730493f`，三輪 review）：CardDB autoload（get_card/get_enemy/all_cards/all_enemies/validate/reload，回傳深拷貝）、14 張佔位卡 + 3 敵人、翻譯雙來源驗證（**CSV 是真理來源**，改 CSV 不重 import 測試會抓 stale）、37 條 headless 測試。
   - imgen 管線（merge `25eb470`，兩輪 review）：`tools/imgen/generate.py`，manifest 驅動、路徑 containment（out/reference 都限 manifest 目錄內）、參考圖鎖風格、63 條測試。
2. **風格校準（原 Wave 4 前置，提前完成）**：錨點定案 `docs/art/style-anchor.png`（Mike 選 d）；4 主題掛參考圖驗證通過，量產可行性已證。**DeeVid 全面退場**（Mike 決定，見 ADR 0003），美術一律大腦直接跑 Gemini API。
3. Steamworks 帳號 **已送件（8/4）**，審核 1–3 工作天。

## 波次計畫（剩餘）

2. **Wave 2 戰鬥核心（下一步，brief 已備）**：`.claude/briefs/wave2-battle-core.md`。重派時注意：brief 內寫的基準 commit 是 8fa5595，實際從**當前 dev HEAD** 切 `feature/battle-core` 即可。單工人直接在主 repo 做（免 worktree）。BattleState 純邏輯類 + 最小 UI，SAN 規則 1&3，七個 effect op 逐一要變異紅證明。
3. **Wave 3 Run 結構**：節點地圖（或線性遭遇串）、戰後獎勵三選一（含 SAN 規則 2：低 SAN 混瘋狂卡入獎勵池）、遺物極簡版、Boss、死亡/勝利結算回主選單。
4. **Wave 4 內容 + 全量美術**：卡牌擴到 30–40 張、敵人 8–10、平衡粗調；美術 manifest 放 repo 根或 assets/（**containment 限制：out 必須在 manifest 目錄下**），全卡圖/敵人/背景/UI 批次生成，掛 `docs/art/style-anchor.png` 當參考圖。
5. **Wave 5 發佈**：音效（CC0）、匯出 Win/Linux、Steam App 建置、商店頁素材（capsule 各尺寸用錨點風格 + 字體排字，**AI 不生字**）、AI disclosure、上傳審核、Coming Soon ≥2 週後發售。

## Mike 待辦

- [ ] 等 Valve 審核信（約 8/5–8/7），過了通知大腦建 App/AppID
- [ ] DeeVid 自行取消訂閱（與專案無關的個人止損）

## 流程備忘（給接手的大腦）

- 驗收必親跑測試 + 自己做變異抽查（本輪 3 次退件都是 reviewer 變異測試抓到的，綠路徑驗收不夠）。
- Reviewer/worker prompt 回報段唯一合法句式：「完成後必須用 SendMessage 回 main（務必帶 summary 參數），不要只結束回合」。
- brief 模板已更新（`~/.claude/skills/brief/SKILL.md`）：變異證明要枚舉全部消費者/同類方法；外部輸入要標信任邊界。
- feature 分支（godot-scaffold / imgen-pipeline）保留中，dev 推 remote（需 Mike 授權）後才刪。`.claude/worktrees/` 兩個殘留 worktree 佔著舊分支，清理時先 `git worktree remove`。
- 低優先 backlog：imgen 測試強度三洞（原子寫入 / validate=True / redirect 接線未驗裝進 opener）、manifest 非字串欄位噴 traceback、`docs/art/style-calibration.md` 還是 DeeVid 版要改寫成 Gemini 管線版。

## 時程

Steam 硬性序列（帳號審核→商店頁審核→Coming Soon 2 週）8/4 已啟動。開發側 Wave 2–5 估 2–3 週，發售最快約 9 月初，瓶頸在 Steam 規定不在開發。
