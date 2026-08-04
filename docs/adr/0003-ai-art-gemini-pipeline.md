# 0003 — 美術全 AI 生成，主力走 Gemini API 腳本管線

50–60 張圖走人工外包或手動網頁生圖都違反「快」；用 `gemini-2.5-flash-image` API（支援參考圖鎖風格）寫成 `tools/imgen/` 腳本，代理可自動跑「生成→檢查→重抽→命名入庫」迴圈，Mike 只在風格校準時看圖。風格鎖定單色墨線版畫（對 AI 不一致性容錯最高，且是克蘇魯原生視覺語言）。Steam 上架勾 AI disclosure。

考慮過：Midjourney（品質最好但無 API，人卡在迴圈裡）、DeeVid（已訂閱，一度規劃做校準 + trailer，2026-08-04 Mike 決定全面不用，校準也走 Gemini API）、本機 SD（免費但調參時間不可控）。
