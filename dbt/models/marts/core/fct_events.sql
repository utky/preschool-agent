{{
    config(
        materialized='incremental',
        unique_key='event_id',
        incremental_strategy='merge',
        partition_by={"field": "event_date", "data_type": "date"},
        cluster_by=["document_id"]
    )
}}

-- LLM が抽出したイベント（int_events__generated）を 1 イベント 1 行に展開するファクトテーブル
WITH generated AS (
    SELECT
        src.document_id,
        src.events_json
    FROM {{ ref('int_events__generated') }} AS src
    WHERE
        src.is_generated
        {% if is_incremental() %}
            AND src.document_id NOT IN (SELECT existing.document_id FROM {{ this }} AS existing)
        {% endif %}
),

unnested AS (
    -- LLMが同一ドキュメントから同じイベントを複数回出力する場合があるため、
    -- (document_id, event_date, event_time, event_title) の組み合わせで重複排除する。
    -- event_descriptionが異なる場合はより詳細な説明（文字数が多い方）を優先する。
    SELECT
        g.document_id,
        JSON_VALUE(ev, '$.event_date') AS event_date_str,
        JSON_VALUE(ev, '$.event_time') AS event_time_str,
        JSON_VALUE(ev, '$.event_title') AS event_title,
        JSON_VALUE(ev, '$.event_description') AS event_description
    FROM generated AS g, UNNEST(JSON_QUERY_ARRAY(g.events_json, '$.events')) AS ev
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY
            g.document_id,
            JSON_VALUE(ev, '$.event_date'),
            COALESCE(JSON_VALUE(ev, '$.event_time'), ''),
            JSON_VALUE(ev, '$.event_title')
        ORDER BY LENGTH(JSON_VALUE(ev, '$.event_description')) DESC
    ) = 1
)

SELECT
    document_id,
    event_title,
    event_description,
    TO_HEX(MD5(CONCAT(document_id, event_date_str, COALESCE(event_time_str, ''), event_title))) AS event_id,
    SAFE.PARSE_DATE('%Y-%m-%d', event_date_str) AS event_date,
    IF(event_time_str IS NOT NULL, SAFE.PARSE_TIME('%H:%M', event_time_str), NULL) AS event_time,
    CURRENT_TIMESTAMP() AS extracted_at
FROM unnested
WHERE
    SAFE.PARSE_DATE('%Y-%m-%d', event_date_str) IS NOT NULL
    AND TRIM(event_title) != ''
