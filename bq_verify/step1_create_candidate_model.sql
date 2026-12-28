-- Step 1: 移行候補モデル（gemini-3.5-flash / 東京リージョン）のリモートモデルを登録
-- データテーブルへの書き込みなし（モデル定義の登録のみ）
-- 短縮名（'gemini-3.5-flash'）だと BigQuery が global エンドポイントを選ぶため、
-- 処理リージョンを asia-northeast1 に固定する目的で完全修飾 URL を指定する
CREATE MODEL IF NOT EXISTS `lofilab.school_agent.gemini_3_5_flash_model`
  REMOTE WITH CONNECTION `lofilab.asia-northeast1.school-agent-vertex-connection`
  OPTIONS (ENDPOINT = 'https://asia-northeast1-aiplatform.googleapis.com/v1/projects/lofilab/locations/asia-northeast1/publishers/google/models/gemini-3.5-flash');
