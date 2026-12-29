{#
  int_events__generated の初回作成用 SELECT。既存の fct_events から LLM を呼ばずに結果を引き継ぐ
  Args:
    events_relation: 既存の fct_events の Relation
  - 過去文書を LLM で再処理すると event_id が変わり、カレンダー登録が重複しうるため既存結果を使う
  - 抽出済みでイベント 0 件の文書も処理済みとして登録する
  - 同じ実行で抽出されたばかりの文書は含めない（次回の実行で LLM に送る）
  - event_time は保存時に書式が失われるため、event_id を再現できる書式（09:00 / 9:00）を選んで戻す
#}
{% macro seed_events_from_fct(events_relation) %}
WITH events AS (
    SELECT
        document_id,
        TO_JSON_STRING(STRUCT(ARRAY_AGG(STRUCT(
            FORMAT_DATE('%Y-%m-%d', event_date) AS event_date,
            IF(
                event_id = TO_HEX(MD5(CONCAT(
                    document_id,
                    FORMAT_DATE('%Y-%m-%d', event_date),
                    COALESCE(FORMAT_TIME('%H:%M', event_time), ''),
                    event_title
                ))),
                FORMAT_TIME('%H:%M', event_time),
                LTRIM(FORMAT_TIME('%k:%M', event_time))
            ) AS event_time,
            event_title,
            event_description
        )) AS events)) AS events_json,
        MAX(extracted_at) AS generated_at
    FROM {{ events_relation }}
    GROUP BY document_id
)

SELECT
    s.document_id,
    COALESCE(e.events_json, '{"events":[]}') AS events_json,
    '' AS ml_generate_text_status,
    TRUE AS is_generated,
    1 AS attempt_count,
    CAST(NULL AS INT64) AS llm_input_tokens,
    CAST(NULL AS INT64) AS llm_output_tokens,
    CAST(NULL AS INT64) AS llm_thoughts_tokens,
    COALESCE(e.generated_at, CURRENT_TIMESTAMP()) AS generated_at
FROM {{ ref('stg_pdf_uploads__extracted_texts') }} AS s
LEFT JOIN events AS e ON s.document_id = e.document_id
WHERE
    s.is_extracted
    AND (s.processed_at IS NULL OR s.processed_at < TIMESTAMP('{{ run_started_at.isoformat() }}'))
{% endmacro %}
