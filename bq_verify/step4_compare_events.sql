-- Step 4: イベント抽出の比較（fct_events 相当）
-- SELECT のみ。テーブルへの書き込みなし。
-- 評価基準: イベント件数差 ≤ ±2 件、日付パース成功率 100%

WITH sample AS (
  SELECT
    s.document_id,
    CONCAT(
      '# 文書情報\n',
      'この文書の発行日: ',
      FORMAT_DATE('%Y年%m月%d日', COALESCE(d.publish_date, DATE(s.updated_at))),
      '\n\n',
      '# 和暦→西暦変換ルール\n',
      '令和元年=2019年、令和2年=2020年、令和3年=2021年、令和4年=2022年、',
      '令和5年=2023年、令和6年=2024年、令和7年=2025年、令和8年=2026年、令和9年=2027年\n\n',
      'PDFから日付が指定されたイベントや予定を全て抽出してください。\n',
      '\n',
      '# 抽出条件\n',
      '以下のキーワードが出現する場合は特に予定に関する記述である可能性が高いです。\n',
      '来月、日時、行事予定、日にち、令和、提出\n\n',
      '# 年の補完ルール\n',
      '年が明記されている場合は、その年に従ってください。\n',
      '月日のみ（例: 「4月7日」）の記述は、発行日に最も近い日付になる年を補完してください。発行日より前の日付になっても構いません。\n',
      '- 発行が2026-12-25で「1月28日」→ 2027-01-28\n',
      '- 発行が2026-03-29で「4月7日」→ 2026-04-07\n',
      '- 発行が2026-03-10で「2月20日」→ 2026-02-20\n',
      'ただし、年間行事予定のように年度全体の予定を示す記述は、その年度（4月〜翌年3月）の範囲で補完してください（例: 令和8年度の年間予定の「3月15日」→ 2027-03-15）。\n',
      '「令和9年度入園」のような対象年度の記述は、受付日や提出期限の年を示すものではありません。\n\n',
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
  FROM `lofilab.school_agent.stg_pdf_uploads__extracted_texts` AS s
  LEFT JOIN `lofilab.school_agent.dim_documents` AS d ON s.document_id = d.document_id
  WHERE s.extracted_markdown IS NOT NULL
  ORDER BY s.updated_at DESC, s.document_id
  LIMIT 12
),

result_flash AS (
  SELECT document_id, ml_generate_text_llm_result AS flash_result
  FROM ML.GENERATE_TEXT(
    MODEL `lofilab.school_agent.gemini_flash_model`,
    TABLE sample,
    STRUCT(
      TRUE AS flatten_json_output,
      '''
      {
        "generationConfig": {
          "temperature": 0.0,
          "maxOutputTokens": 8192,
          "thinkingConfig": {"thinkingBudget": 0},
          "responseMimeType": "application/json",
          "responseSchema": {
            "type": "OBJECT",
            "properties": {
              "events": {
                "type": "ARRAY",
                "items": {
                  "type": "OBJECT",
                  "properties": {
                    "event_date":        {"type": "STRING"},
                    "event_time":        {"type": "STRING", "nullable": true},
                    "event_title":       {"type": "STRING"},
                    "event_description": {"type": "STRING"}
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
  WHERE ml_generate_text_status = ''
),

result_candidate AS (
  SELECT document_id, ml_generate_text_llm_result AS candidate_result
  FROM ML.GENERATE_TEXT(
    MODEL `lofilab.school_agent.gemini_3_5_flash_model`,
    TABLE sample,
    STRUCT(
      TRUE AS flatten_json_output,
      '''
      {
        "generationConfig": {
          "temperature": 0.0,
          "maxOutputTokens": 8192,
          "thinkingConfig": {"thinkingLevel": "MINIMAL"},
          "responseMimeType": "application/json",
          "responseSchema": {
            "type": "OBJECT",
            "properties": {
              "events": {
                "type": "ARRAY",
                "items": {
                  "type": "OBJECT",
                  "properties": {
                    "event_date":        {"type": "STRING"},
                    "event_time":        {"type": "STRING", "nullable": true},
                    "event_title":       {"type": "STRING"},
                    "event_description": {"type": "STRING"}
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
  WHERE ml_generate_text_status = ''
),

-- 各モデルのイベント件数・パース成功率を集計
flash_stats AS (
  SELECT
    document_id,
    ARRAY_LENGTH(JSON_QUERY_ARRAY(flash_result, '$.events')) AS flash_event_count,
    COUNTIF(SAFE.PARSE_DATE('%Y-%m-%d', JSON_VALUE(ev, '$.event_date')) IS NOT NULL)
      AS flash_valid_dates,
    flash_result
  FROM result_flash,
    UNNEST(JSON_QUERY_ARRAY(flash_result, '$.events')) AS ev
  GROUP BY document_id, flash_result
),

candidate_stats AS (
  SELECT
    document_id,
    ARRAY_LENGTH(JSON_QUERY_ARRAY(candidate_result, '$.events')) AS candidate_event_count,
    COUNTIF(SAFE.PARSE_DATE('%Y-%m-%d', JSON_VALUE(ev, '$.event_date')) IS NOT NULL)
      AS candidate_valid_dates,
    candidate_result
  FROM result_candidate,
    UNNEST(JSON_QUERY_ARRAY(candidate_result, '$.events')) AS ev
  GROUP BY document_id, candidate_result
)

SELECT
  f.document_id,
  f.flash_event_count,
  l.candidate_event_count,
  ABS(f.flash_event_count - l.candidate_event_count)   AS count_diff,
  f.flash_valid_dates,
  l.candidate_valid_dates,
  -- 合否判定
  ABS(f.flash_event_count - l.candidate_event_count) <= 2 AS count_ok,
  l.candidate_valid_dates = l.candidate_event_count            AS all_dates_valid,
  -- 生の JSON（詳細確認用）
  f.flash_result                                     AS flash_raw,
  l.candidate_result                                      AS candidate_raw
FROM flash_stats AS f
JOIN candidate_stats  AS l USING (document_id)
ORDER BY count_diff DESC;
