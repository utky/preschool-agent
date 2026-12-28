# ルール: dbt モデルの thinkingLevel は必ず MINIMAL に設定する

## 理由

Gemini の思考トークンは出力トークンとして課金される。
過去に Gemini 2.5 Flash の thinkingBudget の設定漏れで1日¥80〜95のコスト増が発生した（2026-03-06〜03-10）。
Gemini 3.5 Flash は指定を省略すると MEDIUM で思考する。
また `thinkingBudget` は Gemini 3 以降で非推奨で、PDF 入力では `INVALID_ARGUMENT` になる（ADR-006）。

## 必須事項

dbt モデル（`dbt/models/**/*.sql`）で ML.GENERATE_TEXT を使う場合は、
`model_params` の `generationConfig` に必ず `"thinkingLevel": "MINIMAL"` を設定すること。
`thinkingBudget` は使わないこと。

## NG 例

```sql
"thinkingConfig": {
  "thinkingLevel": "HIGH"  -- NG: 思考トークンが課金される
}
"thinkingConfig": {
  "thinkingBudget": 0  -- NG: Gemini 3 以降ではエラーになり得る
}
```

## OK 例

```sql
"thinkingConfig": {
  "thinkingLevel": "MINIMAL"
}
```

## 自動チェック

PostToolUse フック（`.claude/hooks/run-linter.sh`）が、ML.GENERATE_TEXT を使う dbt モデルでの
MINIMAL 以外の指定・指定漏れ・`thinkingBudget` の使用を検出してブロックする。
