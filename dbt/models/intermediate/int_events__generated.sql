{{
    config(
        materialized='incremental',
        unique_key='document_id',
        incremental_strategy='merge',
        cluster_by=['document_id'],
        schema=env_var('DBT_DATASET', 'school_agent'),
        full_refresh=false,
        labels={
            'layer': 'intermediate',
            'application': 'school-agent'
        }
    )
}}

-- 文書ごとのイベント抽出結果（LLM 出力）を 1 文書 1 行で保存する中間モデル
-- イベント 0 件の文書も処理済みとして残し、実行のたびに LLM へ再送されるのを防ぐ
-- 再生成は費用がかかり event_id も変わるため full_refresh は無効にしている
-- 初回作成時は既存の fct_events から LLM を呼ばずに結果を引き継ぐ（seed_events_from_fct）
--
-- プロンプトの要点:
--   - dim_documents.publish_date をプロンプトに渡し、年の推定精度を上げる
--   - 和暦→西暦変換ルールを明示する
--   - 期間イベントを開始/終了の複数イベントに分割する指示を入れる
--   - Few-shot 例を入れる
--   - thinkingLevel は MINIMAL にする（プロンプト詳細化により思考は不要と判断、コスト削減）
--     ※ docs/design/02_pdf_parsing.md の「Thinking無効化」方針に準拠

-- fct_events はこのモデルの下流のため、循環参照を避けて ref() ではなく get_relation で参照する
{% set events_relation = adapter.get_relation(this.database, this.schema, 'fct_events') if execute else none %}

{% if not is_incremental() and events_relation is not none %}

    {{ seed_events_from_fct(events_relation) }}

{% else %}

    WITH source AS (  -- noqa: ST03
        SELECT
            s.document_id,
            CONCAT(
                -- [1] 文書の発行日を冒頭に明示して年推定の根拠を与える
                '# 文書情報\n',
                'この文書の発行日: ',
                FORMAT_DATE(
                    '%Y年%m月%d日',
                    COALESCE(d.publish_date, DATE(s.updated_at))
                ),
                '\n\n',
                -- [2] 和暦→西暦変換ルールを明示
                '# 和暦→西暦変換ルール\n',
                '令和元年=2019年、令和2年=2020年、令和3年=2021年、令和4年=2022年、',
                '令和5年=2023年、令和6年=2024年、令和7年=2025年、令和8年=2026年、令和9年=2027年\n\n',
                'PDFから日付が指定されたイベントや予定を全て抽出してください。\n',
                '\n',
                '# 抽出条件\n',
                '以下のキーワードが出現する場合は特に予定に関する記述である可能性が高いです。\n',
                '来月、日時、行事予定、日にち、令和、提出\n\n',
                -- [3] 年の補完ルールを追加
                '# 年の補完ルール\n',
                '年が明記されている場合は、その年に従ってください。\n',
                '月日のみ（例: 「4月7日」）の記述は、発行日に最も近い日付になる年を補完してください。発行日より前の日付になっても構いません。\n',
                '- 発行が2026-12-25で「1月28日」→ 2027-01-28\n',
                '- 発行が2026-03-29で「4月7日」→ 2026-04-07\n',
                '- 発行が2026-03-10で「2月20日」→ 2026-02-20\n',
                'ただし、年間行事予定のように年度全体の予定を示す記述は、その年度（4月〜翌年3月）の範囲で補完してください（例: 令和8年度の年間予定の「3月15日」→ 2027-03-15）。\n',
                '「令和9年度入園」のような対象年度の記述は、受付日や提出期限の年を示すものではありません。\n\n',
                -- [4] 期間イベントの分割指示を追加
                '# 期間イベントの扱い\n',
                '「〇月△日〜□月▽日まで春休み」のような期間の記述は以下のように別々のイベントとして抽出してください:\n',
                '- 開始日: タイトルを「{行事名} 開始」とする\n',
                '- 終了日: タイトルを「{行事名} 終了」とする\n\n',
                '# 除外条件\n',
                '以下の条件に該当する場合は抽出から除外してください。\n',
                '- 保育内容の表にある日常の活動（M活動、戸外遊び、体操教室、おけいこなど）\n',
                '- 保育内容の表で、休みが続く期間の日別の行（休みの開始・終了は期間イベントとして抽出する）\n',
                '- 各クラス出席停止人数の表\n',
                'ただし、保育内容の表の中でも、式典（始業式・終業式など）、行事、誕生会、訓練、半日保育や降園時刻の変更は必ず抽出してください。\n',
                '\n',
                '# 出力条件\n',
                '- event_date は必ず YYYY-MM-DD 形式（西暦）で出力してください。\n',
                '- 時刻が明記されている場合はevent_timeをHH:MM形式（24時間）で抽出してください。時刻がない場合はnullにしてください。\n\n',
                -- [5] Few-shot 例を追加
                '# 抽出例\n',
                '入力: 「春休みは3月17日(火)から4月4日(土)まで。4月7日(火)より半日保育で保育開始。」\n',
                '発行日が 2026-03-01 の場合の出力例:\n',
                '{"events": [\n',
                '  {"event_date": "2026-03-17", "event_time": null, "event_title": "春休み 開始", "event_description": "春休み開始（3/17〜4/4）"},\n',
                '  {"event_date": "2026-04-04", "event_time": null, "event_title": "春休み 終了", "event_description": "春休み終了（3/17〜4/4）"},\n',
                '  {"event_date": "2026-04-07", "event_time": null, "event_title": "保育開始（半日保育）", "event_description": "在園児の保育開始。4月7日(火)より半日保育。"}\n',
                ']}\n\n',
                '# 抽出対象テキスト\n',
                s.extracted_markdown
            ) AS prompt
        FROM {{ ref('stg_pdf_uploads__extracted_texts') }} AS s
        -- dim_documents から発行日を取得（まだ処理されていない文書は NULL → updated_at にフォールバック）
        LEFT JOIN {{ ref('dim_documents') }} AS d ON s.document_id = d.document_id
        -- 抽出失敗行は staging に残るが、イベント抽出の対象は成功行のみ
        WHERE
            s.is_extracted
            {% if is_incremental() %}
                -- 成功済み（イベント 0 件を含む）と、再試行上限に達した文書は LLM に送らない
                AND s.document_id NOT IN (
                    SELECT existing.document_id FROM {{ this }} AS existing
                    WHERE existing.is_generated OR existing.attempt_count >= {{ var('llm_max_attempts', 3) | int }}
                )
            {% endif %}
    ),

    generated AS (
        SELECT
            document_id,
            ml_generate_text_result,
            ml_generate_text_status
        FROM
            ML.GENERATE_TEXT(
                model `{{ var('gcp_project_id') }}.{{ var('dataset_id') }}.gemini_3_5_flash_model`,
                table source,
                STRUCT(
                    FALSE AS flatten_json_output,
                    '''
                    {
                      "generationConfig": {
                        "temperature": 0.0,
                        "maxOutputTokens": 8192,
                        "thinkingConfig": {
                          "thinkingLevel": "MINIMAL"
                        },
                        "responseMimeType": "application/json",
                        "responseSchema": {
                          "type": "OBJECT",
                          "properties": {
                            "events": {
                              "type": "ARRAY",
                              "items": {
                                "type": "OBJECT",
                                "properties": {
                                  "event_date": {
                                    "type": "STRING"
                                  },
                                  "event_time": {
                                    "type": "STRING",
                                    "nullable": true
                                  },
                                  "event_title": {
                                    "type": "STRING"
                                  },
                                  "event_description": {
                                    "type": "STRING"
                                  }
                                },
                                "required": ["event_date", "event_title", "event_description"]
                              }
                            }
                          }
                        }
                      }
                    }
                    ''' AS model_params
                )
            )
    ),

    parsed AS (
        SELECT
            document_id,
            {{ llm_result_text() }} AS events_json,
            ml_generate_text_result,
            ml_generate_text_status
        FROM generated
    )

    SELECT
        p.document_id,
        p.events_json,
        p.ml_generate_text_status,
        -- 出力が途中で切れた場合も status は空文字列になるため、JSON として読めることまで確認する
        COALESCE(
            p.ml_generate_text_status = '' AND SAFE.PARSE_JSON(p.events_json) IS NOT NULL,
            FALSE
        ) AS is_generated,
        {% if is_incremental() %}
            COALESCE(prev.attempt_count, 0) + 1 AS attempt_count,
        {% else %}
            1 AS attempt_count,
        {% endif %}
        {{ llm_usage_columns('p.ml_generate_text_result') }},
        CURRENT_TIMESTAMP() AS generated_at
    FROM parsed AS p
    {% if is_incremental() %}
        LEFT JOIN {{ this }} AS prev ON p.document_id = prev.document_id
    {% endif %}

{% endif %}
