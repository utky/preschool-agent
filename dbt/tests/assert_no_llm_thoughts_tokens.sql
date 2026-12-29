-- LLM の思考トークンが発生していないかを検知する（severity: warn）
-- thinkingLevel: MINIMAL は思考ゼロの保証ではなく、発生すると出力単価で課金される（ADR-006）
-- 警告が出続けないよう、直近 24 時間に処理した行だけを対象にする
{{ config(severity='warn') }}

WITH llm_calls AS (
    SELECT
        'stg_pdf_uploads__extracted_texts' AS model_name,
        stg.document_id,
        stg.llm_thoughts_tokens,
        stg.processed_at AS called_at
    FROM {{ ref('stg_pdf_uploads__extracted_texts') }} AS stg

    UNION ALL

    SELECT
        'dim_documents' AS model_name,
        dim.document_id,
        dim.llm_thoughts_tokens,
        dim.classified_at AS called_at
    FROM {{ ref('dim_documents') }} AS dim

    UNION ALL

    SELECT
        'int_events__generated' AS model_name,
        gen.document_id,
        gen.llm_thoughts_tokens,
        gen.generated_at AS called_at
    FROM {{ ref('int_events__generated') }} AS gen
)

SELECT
    model_name,
    document_id,
    llm_thoughts_tokens,
    called_at
FROM llm_calls
WHERE
    llm_thoughts_tokens > 0
    AND called_at >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 24 HOUR)
