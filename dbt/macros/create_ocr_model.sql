{% macro create_ocr_model() %}
  {#
    CREATE MODEL IF NOT EXISTS は既存モデルの ENDPOINT を更新しないため、モデル世代ごとに名前を分ける。
    短縮名だと BigQuery が global エンドポイントを選ぶため、東京リージョンの完全修飾 URL を指定する（ADR-006）。
  #}
  CREATE MODEL IF NOT EXISTS `{{ var('gcp_project_id') }}.{{ var('dataset_id') }}.gemini_3_5_flash_model`
  REMOTE WITH CONNECTION `{{ var('vertex_connection_name') }}`
  OPTIONS (
    ENDPOINT = 'https://asia-northeast1-aiplatform.googleapis.com/v1/projects/{{ var('gcp_project_id') }}/locations/asia-northeast1/publishers/google/models/gemini-3.5-flash'
  );
{% endmacro %}
