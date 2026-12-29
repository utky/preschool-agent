{#
  ML.GENERATE_TEXT（flatten_json_output = FALSE）の生レスポンスから本文を取り出す
  Args:
    result_column: 生レスポンスの JSON カラム名
  本文が複数の part に分かれる場合があるため順に連結する。本文がなければ NULL
#}
{% macro llm_result_text(result_column='ml_generate_text_result') -%}
(
            SELECT STRING_AGG(JSON_VALUE(part, '$.text'), '' ORDER BY part_index)
            FROM UNNEST(JSON_QUERY_ARRAY({{ result_column }}, '$.candidates[0].content.parts')) AS part
                WITH OFFSET AS part_index
        )
{%- endmacro %}
