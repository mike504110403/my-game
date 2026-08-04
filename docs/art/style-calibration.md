# 風格校準（DeeVid，5 張測試）

目的：燒 DeeVid 點數校準出「風格錨點圖」，之後 Gemini API 全線生圖都掛這張當參考圖。

## 步驟

1. 用 **Prompt 1（錨點）** 生 4–8 張，選一張「筆觸最乾淨、黑白對比最強」的當錨點。
2. 把錨點圖設為參考圖（reference image），依序跑 Prompt 2–5。
3. 檢查四張是否「像同一個版畫師刻的」：線條粗細、羊皮紙底色、陰影排線方向一致。
4. 一致 → 把錨點圖存到 `docs/art/style-anchor.png`（原始解析度），跟我說校準完成。
5. 不一致 → 換一張錨點重跑 2–5；連換三張都不行就回報我，改試 Gemini 直接校準或 MJ 備案。

## Prompts（模型選 Seedream 4.0 或 Nano Banana，比例 1:1）

**1. 錨點 — 邪教祭司**
```
Antique woodcut etching illustration, 1920s occult book plate style. A hooded cultist priest holding a black candle, face hidden in shadow. Monochrome black ink on aged dark parchment, bold rough hatching lines, high contrast, single blood-red accent on the candle flame. No text, no border. Lovecraftian dread atmosphere.
```

**2. 觸手怪物（敵人）**
```
Antique woodcut etching illustration, same style as reference. A mass of writhing tentacles emerging from a torn rift, suckers detailed in rough ink hatching. Monochrome black ink on aged dark parchment, high contrast, single blood-red accent on the rift glow. No text, no border.
```

**3. 儀式匕首（卡牌）**
```
Antique woodcut etching illustration, same style as reference. An ornate ritual dagger with eldritch runes on the blade, floating above an open grimoire. Monochrome black ink on aged dark parchment, bold hatching, single blood-red accent on the runes. No text, no border.
```

**4. 瘋狂學者（角色）**
```
Antique woodcut etching illustration, same style as reference. A gaunt scholar clutching his head, eyes wide with madness, surrounded by swirling whispering shadows. Monochrome black ink on aged dark parchment, rough expressive hatching, single blood-red accent in the eyes. No text, no border.
```

**5. 沉沒之城（場景背景）**
```
Antique woodcut etching illustration, same style as reference. A cyclopean sunken city with impossible non-Euclidean towers beneath dark waves, tiny fishing boat in foreground for scale. Monochrome black ink on aged dark parchment, atmospheric hatching, single blood-red accent on a distant tower light. No text, no border, wide composition.
```
