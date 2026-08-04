# WIP — Sanity Toll（2026-08-04 開工）

## 已解決策
全部見 `CLAUDE.md` + `docs/adr/`。摘要：Godot 4／run 制 deckbuilder／極簡 SAN／AI 墨線版畫（Gemini API 管線）／英繁雙語／$2.99／Win+Linux／名稱 Sanity Toll。

## 波次計畫
1. **Wave 1 ✅ 完成（2026-08-04）**：imgen 管線（25eb470，兩輪 review）+ Godot 骨架（730493f，三輪 review）皆 merge 回 dev。退件 3 次，教訓已修進 brief 模板源頭（枚舉消費者、信任邊界）。
   - feature 分支未刪（規則：dev 推 remote 後才刪）。
   - 低優先 backlog：imgen 測試強度三洞（原子寫入/validate=True/redirect 接線）、manifest 非字串欄位噴 traceback、review 對話式註解清理。
   - **Wave 4 注意**：imgen out 路徑 containment 限制在 manifest 所在目錄下——全量美術 manifest 要放 repo 根（或 assets/）。
2. Wave 2：戰鬥核心 loop（出牌/能量/敵人意圖/SAN 三規則）。
3. Wave 3：Run 結構（地圖節點、獎勵、遺物、Boss）。
4. Wave 4：內容填充（40 卡、8–10 敵、平衡）+ 全量美術生成。
5. Wave 5：整合打磨、音效（CC0）、匯出 Win/Linux、Steam 上傳 + 商店頁。

## Mike 待辦（平行跑）
- [x] Steamworks 註冊已送出（2026-08-04）— 審核 1–3 工作天，過了通知大腦建 App/拿 AppID
- [ ] AI Studio 設 spend cap $13–14
- ~~DeeVid~~（2026-08-04 Mike 決定不用：校準與全量美術一律大腦直接 call Gemini API；DeeVid 僅剩自行取消訂閱）
- [ ] 風格錨點：大腦生成候選 → Mike 挑一張定案存 `docs/art/style-anchor.png`

## 下一步
Wave 1 兩工人驗收（headless 測試親自跑）→ code-reviewer → merge --no-ff 回 dev → 派 Wave 2。
