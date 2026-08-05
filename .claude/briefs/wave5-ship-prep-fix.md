# Brief: Wave 5a 修正輪 — review 打回項（feature/ship-prep 續作）

## 目標
堵住「非遊戲資產進出貨 pck」+ 音效接線細節 + 測試真守護。在 `feature/ship-prep`（HEAD 71ef0d1）加 commit。

## 範圍
可動：`docs/.gdignore`（新）、`docs/steam/**`（icon_1024 搬入）、`assets/icon_1024.png*`（搬走）、`icon.svg`+`icon.svg.import`（刪）、`scenes/battle.gd`、`scenes/sfx.gd`、`scenes/main_menu.gd`、`scenes/reward.gd`、`scenes/settlement.gd`（僅 SFX 相關行）、`tests/sfx_wiring_tests.gd`、`tools/capture/capture_screens.gd.uid`（補 commit）、`build/**`（重匯，被 ignore）。
不碰：其他一切。

## 修正項（reviewer 處方照做；互斥/與現實不符 → SendMessage 回報）

### MAJOR（同源一次修）
1. `docs/` 放空檔 `.gdignore`（擋 import + export）。
2. `assets/icon_1024.png` 移到 `docs/steam/icon_1024.png`，其 `.import` 刪除（進 docs 後不再被匯入）。`assets/icon.png`（256，project icon）不動。
3. 刪 `icon.svg` + `icon.svg.import`（project.godot 已不引用）。
4. 補 `tools/capture/capture_screens.gd.uid` 進 commit。
5. **重跑兩個匯出**（先清 build/），驗證：(a) 產物存在 + log 無 ERROR；(b) `grep` pck/exe 確認 `docs/steam` 路徑字串不存在（上一輪 icon_1024 在 offset 186422188 被找到過，這次必須找不到 docs 相關資產）；(c) 匯出後 `git status --short` 乾淨（截圖不再產生 .import）。

### MINOR（音效行為）
6. 戰鬥開場起手 5 張補播 card_draw（_ready setup 成功後一次）。
7. san_loss 播放條件加 `_battle.player_san() > 0`（play_card 之前取值）——SAN 已歸零打褻瀆卡不響。
8. `_play_end_turn_sfx` 開頭加 `if not result.get("ok", false): return`。
9. battle.gd:111 `hand()` 呼叫兩次 → 先存局部變數。
10. san_loss 同幀雙播收斂：san_cost 判定與 effects 迴圈共用一個布林，迴圈完只播一次。
11. sfx.gd：stream 為 null 就 return 不掛節點；finished 連接用 CONNECT_ONE_SHOT。
12. `class_name SFX` 與四處 `const SFX := preload` 擇一（建議：留 class_name、刪四處 const；改完全套測試要綠）。

### MINOR（測試）
13. sfx_wiring_tests 改真守護：掃 `scenes/*.gd` 原始碼抽 `SFX.play("...")` 字串當 roster，逐一斷言對應 wav 存在（FileAccess+ResourceLoader 雙斷言照舊）；刪掉同義反覆的 `SFX_NAMES.size() == 9`。變異：在任一場景加一行 `SFX.play("nonexistent")` → 紅（實跑附輸出，還原後綠）。

### 裁定不修（不要動）
- quit 前 click 聽不到（純裝飾）、reward 連點仍響 click（符合 brief 字面）。

## 驗收標準（可執行）
1. 全套測試綠（附輸出）。2. `--quit-after 2` 無 error。3. 修正項 5 的三項驗證輸出（ls -lh、log 尾段、pck grep 結果、git status）。4. 修正項 13 變異紅→綠（附輸出）。5. 修正項逐條對照。

## 紀律
/tdd。變異驗證後乾淨還原。

## 禁止事項
不動 BattleState/RunState 邏輯；不動截圖與 capsule 檔案本身；不 push；不動 dev/main；不碰 wip.md。

## 回報格式
done 必附：commit + diff --stat、驗收 1–5 全部輸出、修正項逐條對照。
完成後**必須用 SendMessage 回 main（務必帶 summary 參數）**，不要只結束回合。
