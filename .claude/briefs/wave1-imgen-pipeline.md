# Brief: Wave 1 — Gemini 生圖管線（feature/imgen-pipeline）

## 目標
建 `tools/imgen/` 生圖管線：讀 manifest JSON 批次呼叫 `gemini-2.5-flash-image`，支援參考圖鎖風格，產出命名好的 PNG。Wave 4 全量美術靠它自動跑。

## 範圍
可動：`tools/imgen/**`、`.gitignore`（只加 `tools/imgen/out/` 一行）。其他一律不碰。

## Seam（測試邊界）
CLI（python3，只用標準庫）：
- `python3 tools/imgen/generate.py --manifest <path> --dry-run` → 驗證 manifest 格式與 key 檔存在、列出將生成清單、**不打 API**、exit 0。
- `python3 tools/imgen/generate.py --manifest <path> [--only <id>]` → 逐項呼叫 API 存 PNG。
- manifest 格式：`{"defaults": {"style_suffix": str, "reference_image": path|null}, "images": [{"id", "prompt", "out"}]}`
- 單元測試：`python3 -m unittest discover tools/imgen` → 綠。

API：POST `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-image:generateContent`，header `x-goog-api-key`；key 讀 `~/.config/gemini/api-key`（strip whitespace）。參考圖以 inline_data(base64) 附進 contents；回應取 inlineData base64 存檔。細節以官方文件核對：https://ai.google.dev/gemini-api/docs/image-generation

## 驗收標準（可執行）
1. `python3 -m unittest discover tools/imgen` 全綠（附輸出）：manifest 解析/驗證、輸出路徑組裝、API 回應解析（用假 response fixture，不打真 API）。
2. **變異必紅**：manifest 項目缺 `prompt` 欄位 → 驗證測試必須紅（附輸出）→ 還原綠。
3. `--dry-run` 對 `tools/imgen/manifest.example.json`（含 2 個測試項）輸出清單、exit 0（附輸出）。
4. 真實 smoke test 一次：`--only` 對其中 1 項打真 API，產出合法 PNG 到 `tools/imgen/out/`（gitignored），附 `file` 指令輸出證明 PNG 與尺寸。**真實呼叫含重試上限 2 次。**
5. key 不出現在任何 commit 檔案與 log 輸出。

## 紀律
/tdd。錯誤處理：API 非 200 / 回應無圖 → 印錯誤與項目 id、continue 其他項、結束 exit 1；429 退避重試一次。

## 禁止事項
不裝第三方套件（requests 也不行，用 urllib）；真實 API 呼叫總計 ≤2 次；不生成全量美術；不碰 `tools/imgen/` 與 `.gitignore` 一行以外的檔案；不 push；key 不寫進任何檔案。

## 回報格式
done 時必附，缺一視同未完成：
1. commit hash + `git diff --stat`
2. 測試實際執行輸出（含變異紅 → 還原綠兩段、dry-run、smoke test）
3. 驗收標準逐條對照：達成/未達成/部分達成＋原因
