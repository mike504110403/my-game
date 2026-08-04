# WIP — Sanity Toll（2026-08-04 開工）

## 已解決策
全部見 `CLAUDE.md` + `docs/adr/`。摘要：Godot 4／run 制 deckbuilder／極簡 SAN／AI 墨線版畫（Gemini API 管線）／英繁雙語／$2.99／Win+Linux／名稱 Sanity Toll。

## 波次計畫
1. **Wave 1（進行中）**：Godot 專案骨架 + 資料 schema + i18n + 測試框架（`feature/godot-scaffold`）；Gemini 生圖腳本（`feature/imgen-pipeline`）。
2. Wave 2：戰鬥核心 loop（出牌/能量/敵人意圖/SAN 三規則）。
3. Wave 3：Run 結構（地圖節點、獎勵、遺物、Boss）。
4. Wave 4：內容填充（40 卡、8–10 敵、平衡）+ 全量美術生成。
5. Wave 5：整合打磨、音效（CC0）、匯出 Win/Linux、Steam 上傳 + 商店頁。

## Mike 待辦（平行跑）
- [ ] Steamworks 註冊 + $100 + 稅表（`docs/steam/steamworks-setup.md`）— 審核 1–3 天
- [ ] AI Studio 設 spend cap $13–14
- [ ] DeeVid 關自動續訂
- [ ] DeeVid 風格校準 5 張（`docs/art/style-calibration.md`），選出錨點圖存 `docs/art/style-anchor.png`

## 下一步
Wave 1 兩工人驗收（headless 測試親自跑）→ code-reviewer → merge --no-ff 回 dev → 派 Wave 2。
