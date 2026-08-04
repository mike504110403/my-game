# Brief: Wave 5a — 出貨前置（feature/ship-prep）

## 目標
音效接線、遊戲 icon、Win/Linux 匯出設定與實際匯出驗證、商店截圖。素材已備妥於 scratchpad（大腦產出，直接複製進 repo）。

## 素材來源（唯讀，複製進 repo 後不再依賴）
- 音效 9 支：`/private/tmp/claude-502/-Users-mike/6016ae10-8e71-4209-b889-b57f26e42883/scratchpad/sfx/out/*.wav` → 複製到 `assets/sfx/`
- icon：同 scratchpad `keyart/icon/icon_256.png` → 複製為 `assets/icon.png`；`icon_1024.png` → `assets/icon_1024.png`（Steam 用，暫存 repo）

## 範圍
可動：`assets/sfx/**`（新）、`assets/icon*.png`（新）、`scenes/**`、`project.godot`（僅 icon 設定與必要的 audio 匯入設定）、`export_presets.cfg`（新）、`.gitignore`（加 build/）、`tests/**`、wav/png 的 `.import`（全部 commit）。
不碰：`src/**`、`data/**`、`translations/**`、`tools/`、`docs/`、既有 png。

## 規格（照做；互斥/與現實不符 → SendMessage 回報）
1. **音效接線**（AudioStreamPlayer，音量適中 -6dB 起調）：
   - 所有 Button pressed → `click.wav`（可做共用 helper 或每場景接）
   - battle：出牌成功 → `card_play.wav`；敵方 damage 命中玩家 → `hit.wav`；敵方回合玩家 block 有吸收 → `block.wav`；玩家 san 下降（打褻瀆卡或敵方侵蝕）→ `san_loss.wav`；勝利顯示 → `victory.wav`；敗北顯示 → `defeat.wav`；回合開始抽牌 → `card_draw.wav`
   - reward：獲得遺物顯示時 → `relic_gain.wav`
   - 事件判定一律從 BattleState 回傳的事件字典讀（play_card/end_turn 的 events），不要自己猜狀態差分
2. **icon**：`project.godot` 的 `application/config/icon` 指到 `res://assets/icon.png`。
3. **export_presets.cfg**：兩個 preset——"Windows Desktop"（x86_64）與 "Linux"（x86_64），輸出路徑 `build/windows/sanity-toll.exe`、`build/linux/sanity-toll.x86_64`，embed_pck=true。`.gitignore` 加 `build/`。模板已安裝（4.7.1.stable）。
4. **實際匯出驗證**：`godot --headless --path . --export-release "Windows Desktop" build/windows/sanity-toll.exe` 與 Linux 同款。驗收 = 兩個輸出檔存在、大小 > 50MB（含 pck）、匯出 log 無 ERROR。（mac 上無法執行這兩個產物，不要求跑。）
5. **截圖 5 張 1920×1080**（`docs/steam/screenshots/`，不含 UI 除錯資訊）：寫一支臨時 capture script 以視窗模式開遊戲、用固定 seed 走到指定畫面（主選單、戰鬥出牌前、戰鬥有 block/意圖狀態、獎勵三選一、結算勝利），`get_viewport().get_texture().get_image().save_png()`。視窗尺寸暫調 1920×1080 再還原。**若此環境拿不到顯示（非 headless 跑不起來），回報後把此項標未達成，其餘照交**——截圖可由大腦或 Mike 後補。capture script 可留 `tools/capture/`（commit）。
6. **測試**：音效檔完整性測試（9 支 wav 對 ResourceLoader.exists，比照 art_wiring_tests 模式，同時 FileAccess+ResourceLoader 雙斷言）。變異：移走一支 wav 的 .import → 紅。

## 驗收標準（可執行）
1. 全套測試綠（附輸出）。2. `--quit-after 2` 無 script error。3. 規格 6 變異紅→綠（附輸出）。4. 兩個匯出產物存在 + ls -lh 輸出 + 匯出 log 尾段。5. git status 乾淨（build/ 被 ignore）。6. 截圖 5 張或標註未達成原因。

## 紀律
/tdd。從 dev HEAD（a9e0db2）切 `feature/ship-prep`。變異驗證後乾淨還原。

## 禁止事項
不動邏輯層（battle.gd 只加音效呼叫，不改流程）；不 push；不動 dev/main；不碰 wip.md；不重新生成任何素材。

## 回報格式
done 必附：commit + diff --stat、變異紅→綠輸出、全套綠輸出、匯出產物 ls -lh + log 尾段、截圖清單或未達成說明、驗收逐條對照。
完成後**必須用 SendMessage 回 main（務必帶 summary 參數）**，不要只結束回合。
