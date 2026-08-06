# WIP — Sanity Toll（更新：2026-08-06 收斂點 #5，P3 轉錄完成合入 dev + mac demo 已打包）

> 新 session 從這份文件接手。共識見 `CLAUDE.md` + `docs/adr/`（0006 轉向）。

## 接手順序（依序做，別跳）

1. **等 Mike 玩《霧港》demo 的手感回饋**（demo 已交付：`build/mac/sanity-toll.zip`，內含 Sanity Toll.app）→ 回饋過了才進 P4（擴 A 規模）；不過就回 P1/P3 調。
2. P4 動工前照全域流程：先討論範圍再拆任務（3 線／60~80 事件／6~8 結局 + 平衡）。

## 現況快照

- **dev HEAD `7919ce3`**：P3 C 線《霧港》內容整包 `merge --no-ff` 落地（**領先 origin/dev，未推 remote，推前問 Mike**）。全套測試在 dev 綠（ALL TESTS PASSED，629 斷言）。feature/c-line-content、wt/ 分支、worktree 均已清理，無 agent 在跑。
- **P3 完成內容**：25 事件 + 3 結局機械轉錄（雙語 CSV）、插圖接線 + .import 全 commit、reachability 重寫（混合設計：BFS + 三條腳本化 walkthrough，含強制發狂 16 步路線與 step-13 中途斷言）、五個引擎測試檔與真實內容解耦、內容 review 修正輪 F1-F6（brief: p3-transcribe / p3-test-decouple / p3-decouple-fix / p3-content-fix，均在 `.claude/briefs/`）。
- **修正輪驗收記錄（2026-08-06 本 session）**：p3-content-fix 工人寫完未驗證未 commit 即中斷；大腦親自接手驗收——全套綠、變異 2a（SAN 抽乾→walkthrough 必紅）與 2b（宣告優先→transition 種類斷言必紅 got 'goto'）均證套上且必紅、還原 diff 為空；F2-F6 逐項肉眼查核。**Mike 裁定跳過複審直接合併**（code-reviewer 已派出後被撤回，此為本輪唯一未跑完的 review chain 環節）。
- **mac demo 打包（2026-08-06）**：套 `.claude/mac-demo-preset.patch` → `--export-pack` → 中立目錄 export_smoke PASSED → `--export-release` 出 `build/mac/sanity-toll.zip`（184MB，ad-hoc 簽章 codesign -v 過）。patch 已反向還原，working tree 乾淨。macOS preset 維持不進 tree（正式只出 Win+Linux）。
- 美術 API 累計約 $3.2。

## P 波計畫（轉向後）

1. ~~P1 事件引擎 + 刪戰鬥~~ ✅
2. ~~P2a 局外成長核心邏輯~~ ✅　~~P2b 接線 + UI~~ ✅
3. ~~P3 C 線內容轉錄~~ ✅（2026-08-06 合入 dev）→ **Mike 驗證 demo 中**（手感關卡）
4. **P4 擴 A 規模**（驗證過才動）：3 線／60~80 事件／6~8 結局 + 平衡。
5. **P5 商店重置 + 發佈**：文案改寫、新截圖、Coming Soon（≥2 週）、上傳、發售（目標 10 月初）。

## Mike 待辦

- [ ] 玩《霧港》demo（`build/mac/sanity-toll.zip` 解壓開 Sanity Toll.app；ad-hoc 簽章首次開啟若被 Gatekeeper 擋，右鍵→打開）
- [ ] 等 Valve 審核信，過了通知大腦建 App/AppID（不受轉向影響）
- [ ] DeeVid 自行取消訂閱

## 流程備忘（給接手的大腦）

- **新開 worktree 首次要 `godot --headless --path . --import` 建快取**（約 1-2 分鐘），否則 headless 測試因 class_name 全域符號表沒建立而假性 Parse Error。主 checkout 收到新圖也要重跑 --import。
- 驗收必親跑測試 + 自己做變異抽查（抽工人沒做過的）；派任何子代理都帶「SendMessage 回 main（帶 summary），idle 不算回報」句式。
- 變異還原一律 cp 備份法，禁 `git checkout --`；每發變異先印出套用後片段證明「真的套上了」再看紅綠。FAIL 明細走 stderr——抓紅要 `2>&1` 存檔再 grep，別只看 stdout。
- brief 模板教訓清單見 `~/.claude/skills/brief/SKILL.md`。
- `_ready()` 內播音效必須走 sfx.gd 的 deferred 路徑（勿回退成同步 add_child）。
- **低優先 backlog**：
  - **順路發現（P3 修正輪）**：`src/data/event_db.gd:42` doc comment 仍引用已刪除的 `ev_finale.rest`——一行修正，下次動 src/ 順手帶掉。
  - **M2**：測試 harness 偵測不到測試中途 SCRIPT ERROR + **N6** null-tree 噪音清理（M2 的前置）。動測試跑法約定前先討論。
  - **N4**：SaveData 型別重構（`src/data/json_array_loader.gd:23`）。
  - N7 真實資料格式符測試恆真、N8 `tr(key) % value` 無格式符簽章防護——P4 灌文案時一併考慮。
  - imgen 測試三洞、style-calibration.md 改寫、capture_screens.gd 被打進 pck（exclude_filter 排除）。

## 時程

Mike 驗證 demo → A 規模 1~2 週（P4）→ Coming Soon ≥2 週 → 發售目標 10 月初。
