-- イベント抽出に失敗したままの文書を検知する（severity: warn）
-- 再試行の上限に達した文書は自動では処理されないため、ここで気づけるようにする
{{ config(severity='warn') }}

SELECT
    gen.document_id,
    gen.attempt_count,
    gen.ml_generate_text_status AS detail
FROM {{ ref('int_events__generated') }} AS gen
WHERE NOT gen.is_generated
