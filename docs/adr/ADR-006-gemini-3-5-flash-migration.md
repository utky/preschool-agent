# ADR-006: Gemini 3.5 Flash（東京リージョン）への移行

## Status
Accepted（ADR-002 のモデル選定と ADR-004 の `thinkingBudget: 0` 指定を置き換える）

## Context

`gemini-2.5-flash` の Vertex AI での終了日は 2026-10-20。2026-12-28 時点でも応答しているが、いつ停止してもおかしくない。
同日に後継候補を本プロジェクトから実際に呼び出して確認した。

| モデル | asia-northeast1 | 思考の抑制 |
|---|---|---|
| gemini-3.1-flash-lite / 3.5-flash-lite | 404（global のみ） | MINIMAL 可 |
| gemini-3.6-flash / 3.7-flash | 404 | — |
| gemini-3.8-flash | 利用可 | MINIMAL 不可（最小 LOW） |
| gemini-3.5-flash | 利用可 | MINIMAL 可 |

- `gemini-3.8-flash` は `thinkingBudget: 0` を渡しても一部の行で思考が動き、`maxOutputTokens` を使い切って JSON が途切れた（文書種別が NULL になる）
- `gemini-3.5-flash` は PDF 入力に `thinkingBudget: 0` を渡すと全件 `INVALID_ARGUMENT` になる。`thinkingLevel: "MINIMAL"` なら思考トークン 0 で全件成功した

## Decision

1. dbt とチャットのモデルを `gemini-3.5-flash`（asia-northeast1）にする
2. 思考の抑制は `thinkingBudget: 0` ではなく `thinkingLevel: "MINIMAL"` で指定する（省略時の既定は MEDIUM のため省略禁止）
3. BigQuery リモートモデルの ENDPOINT はリージョン付きの完全修飾 URL で指定する。短縮名だと BigQuery が global エンドポイントを選び、園の文書の処理先が東京以外になり得る
4. リモートモデル名は `gemini_3_5_flash_model` とし、モデル世代ごとに名前を分ける。`CREATE MODEL IF NOT EXISTS` は既存モデルの ENDPOINT を更新しないため、同名のままでは切り替わらない

5. チャットの `maxSteps` は 10 にする。3.5 Flash は検索を多く重ねるため、Mastra 既定の 5 では回答前に打ち切られて空の回答になることがあった

## 品質比較（2026-12-28、現行 gemini-2.5-flash との比較）

| 工程 | 標本 | 結果 | 基準 |
|---|---|---|---|
| 文書種別分類 | 30件 | 一致 25件（83%）。不一致はすべて「チャッピーだより」系 | ≥ 80%: 合格 |
| OCR | 13件 | 全件成功。文字数差は最大 18% | ≤ 20%: 合格 |
| イベント抽出 | 12件 | 日付は全件有効。4件で件数差が ±2 を超過 | ±2: 未達 |

イベントの件数差は、冬休みの日別の重複、お遊戯会の演目ごとの時間割、日次の保育内容が抽出されなくなったことが主な要因。
一方、たんぽぽ通信 12.18 では「2学期終業式」「3学期始業式」も抽出されなくなった（この 2 件は同時期の他の文書からは抽出されている）。

## Consequences

**得られるもの**:
- 終了日を過ぎたモデルへの依存を解消（3.5 Flash の終了日は 2027-05-19 以降）
- 処理先を東京リージョンに維持

**失うもの / トレードオフ**:
- 単価が上がる（100万トークンあたり入力 $0.30 → $1.65、出力 $2.50 → $9.90）。文書 1 件あたり約 $0.02、月 20 件で約 $0.4 の見込み（チャットを除く）
- 抽出済みの文書は再処理しないため、移行前後でイベントの粒度が異なる
- 「チャッピーだより」系の分類が揺れる。必要なら GCS の `document_type_rules` に識別ルールを追加する
