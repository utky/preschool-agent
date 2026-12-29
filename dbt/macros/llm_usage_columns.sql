{#
  ML.GENERATE_TEXT（flatten_json_output = FALSE）の生レスポンスからトークン使用量を取り出す
  Args:
    result_column: 生レスポンスの JSON カラム名
  思考トークンは発生しなかった場合フィールド自体が省略されるため 0 とみなす（呼び出し失敗時は NULL）
#}
{% macro llm_usage_columns(result_column='ml_generate_text_result') -%}
CAST(JSON_VALUE({{ result_column }}, '$.usage_metadata.prompt_token_count') AS INT64) AS llm_input_tokens,
    CAST(JSON_VALUE({{ result_column }}, '$.usage_metadata.candidates_token_count') AS INT64) AS llm_output_tokens,
    IF(
        JSON_QUERY({{ result_column }}, '$.usage_metadata') IS NULL,
        NULL,
        COALESCE(CAST(JSON_VALUE({{ result_column }}, '$.usage_metadata.thoughts_token_count') AS INT64), 0)
    ) AS llm_thoughts_tokens
{%- endmacro %}
