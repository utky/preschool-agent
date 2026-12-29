{#
  出力先データセットの混在を検知し、何も実行せずに停止する（on-run-start の先頭で実行）
  検証用データセットで実行したつもりが、一部のモデルだけ本番に書き込む事故を防ぐ
  - 全モデルと target の出力先が var('dataset_id') と一致すること
  - 検証用データセットでは、本番バケットへ書き込む exports を実行しないこと
  Args:
    resources: 実行対象の unique_id 一覧（省略時は実際の選択結果。run-operation での動作確認用）
#}
{% macro assert_consistent_datasets(resources=none) %}
  {% if execute %}
    {% set expected = var('dataset_id') %}
    {% set mismatched = [] %}
    {% if target.schema != expected %}
      {% do mismatched.append('target（profiles.yml）=' ~ target.schema) %}
    {% endif %}
    {% for node in graph.nodes.values() if node.resource_type == 'model' and node.schema != expected %}
      {% do mismatched.append(node.name ~ '=' ~ node.schema) %}
    {% endfor %}
    {% if mismatched %}
      {{ exceptions.raise_compiler_error('出力先が ' ~ expected ~ ' と一致しないため中止しました: ' ~ mismatched | join(', ')) }}
    {% endif %}
    {% if expected != 'school_agent' and var('api_data_bucket_name') == 'school-agent-lofilab-api-data' %}
      {% for id in (resources if resources is not none else selected_resources) if '.exp_api__' in id %}
        {{ exceptions.raise_compiler_error('検証用データセットから本番バケットへ出力しようとしたため中止しました: ' ~ id ~ '（--exclude exports を付けてください）') }}
      {% endfor %}
    {% endif %}
  {% endif %}
{% endmacro %}
