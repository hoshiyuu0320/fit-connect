-- =============================================================================
-- Migration: trainers_booking_settings
-- 予約スケジュールグリッド（#148）その4: トレーナーの予約の設定を public.trainers の列で持つ
--
-- テスト: supabase/tests/trainers_booking_settings_test.sql
--
-- 足す列（すべて NOT NULL DEFAULT。既存の行には既定値が入る）:
--   booking_session_minutes       integer DEFAULT 60 CHECK IN (30, 45, 60, 90, 120)
--     1 回のセッションの長さ（分）。sessions.duration_minutes の既定値 60 と揃える
--   booking_buffer_minutes        integer DEFAULT 0  CHECK IN (0, 5, 10, 15, 30)
--     セッションとセッションの間に空ける時間（分）。既定値 0 の理由: 今は間を空ける仕組みが無く、
--     セッションは長さ 60 分で間を空けずに作られている。0 なら今の動きのままで、設定を開かない
--     トレーナーの空き枠の計算（フェーズ B）も変わらない
--   booking_cancel_deadline_hours integer DEFAULT 24 CHECK IN (12, 24, 48, 72)
--     顧客がキャンセルできる期限（開始の何時間前まで）
--   booking_window_weeks          integer DEFAULT 4  CHECK BETWEEN 1 AND 12
--     顧客が何週先まで予約できるか。この PR では画面に表示するだけで、Web の API からは変えない
--   CHECK はそれぞれ名前を付ける（trainers_booking_*_check）
--
-- 権限（列単位の GRANT は足さない。今の trainers の方式のままで次のとおりになる）:
--   - authenticated の SELECT: テーブル単位の SELECT（20261128000000）があるので、新しい列も読める。
--     読める行は RLS のとおり（トレーナーは自分の行、顧客は担当トレーナーの行）。
--     顧客の予約画面（フェーズ B）で、顧客が担当トレーナーの設定を読むのに要る
--   - authenticated の INSERT / UPDATE: trainers は 20260712000000 §4 で列単位の GRANT に絞ってあり、
--     許すのは「クライアントが実際に書く列」だけ（fcm_token・プレゼンス・プロフィール）。
--     この 4 列はクライアントから直接は書かず、Web の API（/api/trainers/booking-settings。
--     service_role の supabaseAdmin）で値を検証して書くので、GRANT しない（authenticated は書けない）
--   - anon: 列単位の SELECT は id・name・profile_image_url だけ（20261128000000）。新しい列は読めない
--   - service_role: テーブル単位の権限（ALTER DEFAULT PRIVILEGES）で読み書きできる
--   - RLS のポリシーは変えない
--
-- 影響範囲:
--   - Web / Mobile とも trainers を select * で読む。列が増えるだけで、既存のコードは壊れない
--   - trainers_rls_test.sql の 1b（anon が読める列は 3 列だけ）は列を pg_attribute から全部取る。
--     新しい列は anon に読めないので、そのまま通る
--   - Realtime（trainers は supabase_realtime にある）の通知にも新しい列が載る（同じ行と列の権限に従う）
--
-- 冪等性: 列は ADD COLUMN IF NOT EXISTS。CHECK は名前で有無を見てから足す。
--   COMMENT は再実行しても結果が変わらない
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. 列
-- -----------------------------------------------------------------------------
ALTER TABLE public.trainers
  ADD COLUMN IF NOT EXISTS booking_session_minutes integer NOT NULL DEFAULT 60,
  ADD COLUMN IF NOT EXISTS booking_buffer_minutes integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS booking_cancel_deadline_hours integer NOT NULL DEFAULT 24,
  ADD COLUMN IF NOT EXISTS booking_window_weeks integer NOT NULL DEFAULT 4;

-- -----------------------------------------------------------------------------
-- 2. CHECK（名前で有無を見てから足す）
-- -----------------------------------------------------------------------------
DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      ('trainers_booking_session_minutes_check',
       'CHECK (booking_session_minutes IN (30, 45, 60, 90, 120))'),
      ('trainers_booking_buffer_minutes_check',
       'CHECK (booking_buffer_minutes IN (0, 5, 10, 15, 30))'),
      ('trainers_booking_cancel_deadline_hours_check',
       'CHECK (booking_cancel_deadline_hours IN (12, 24, 48, 72))'),
      ('trainers_booking_window_weeks_check',
       'CHECK (booking_window_weeks BETWEEN 1 AND 12)')
    ) AS t(conname, def)
  LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_constraint
       WHERE conrelid = 'public.trainers'::regclass
         AND conname = r.conname
    ) THEN
      EXECUTE format('ALTER TABLE public.trainers ADD CONSTRAINT %I %s', r.conname, r.def);
    END IF;
  END LOOP;
END $$;

-- -----------------------------------------------------------------------------
-- 3. COMMENT
-- -----------------------------------------------------------------------------
COMMENT ON COLUMN public.trainers.booking_session_minutes IS
  '予約の 1 回のセッションの長さ（分）。30 / 45 / 60 / 90 / 120。'
  'Web の API（service_role）で書く。authenticated は読めるが書けない（列単位の GRANT なし）';
COMMENT ON COLUMN public.trainers.booking_buffer_minutes IS
  'セッションの間に空ける時間（分）。0 / 5 / 10 / 15 / 30。既定値 0 = 今までどおり間を空けない。'
  'Web の API（service_role）で書く';
COMMENT ON COLUMN public.trainers.booking_cancel_deadline_hours IS
  '顧客がキャンセルできる期限（セッション開始の何時間前まで）。12 / 24 / 48 / 72。'
  'Web の API（service_role）で書く';
COMMENT ON COLUMN public.trainers.booking_window_weeks IS
  '顧客が何週先まで予約できるか（1〜12）。#148 では表示だけで、Web の API からは変えない';

-- -----------------------------------------------------------------------------
-- 4. 確かめる（違えば例外で止め、この migration ごと戻す。別の付与者の GRANT が残る場合に備える）
-- -----------------------------------------------------------------------------
DO $$
DECLARE
  v_cols text[] := ARRAY['booking_session_minutes', 'booking_buffer_minutes',
                         'booking_cancel_deadline_hours', 'booking_window_weeks'];
  v_bad  text;
BEGIN
  -- (a) CHECK が 4 本ある（検証済み）
  SELECT string_agg(n, ', ')
    INTO v_bad
    FROM unnest(ARRAY['trainers_booking_session_minutes_check',
                      'trainers_booking_buffer_minutes_check',
                      'trainers_booking_cancel_deadline_hours_check',
                      'trainers_booking_window_weeks_check']) AS n
   WHERE NOT EXISTS (
     SELECT 1 FROM pg_constraint con
      WHERE con.conrelid = 'public.trainers'::regclass
        AND con.conname = n AND con.contype = 'c' AND con.convalidated);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'trainers の予約の設定の CHECK が無いか未検証: %', v_bad;
  END IF;

  -- (b) anon は新しい列を読めない・書けない
  SELECT string_agg(format('%s（%s）', c, p), ', ')
    INTO v_bad
    FROM unnest(v_cols) AS c
   CROSS JOIN unnest(ARRAY['SELECT', 'INSERT', 'UPDATE']) AS p
   WHERE has_column_privilege('anon', 'public.trainers', c, p);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'trainers の anon が予約の設定の列の権限を持っている: %', v_bad;
  END IF;

  -- (c) authenticated は読めるが、INSERT / UPDATE はできない
  SELECT string_agg(c, ', ')
    INTO v_bad
    FROM unnest(v_cols) AS c
   WHERE NOT has_column_privilege('authenticated', 'public.trainers', c, 'SELECT');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'trainers の authenticated が予約の設定の列を読めない: %', v_bad;
  END IF;

  SELECT string_agg(format('%s（%s）', c, p), ', ')
    INTO v_bad
    FROM unnest(v_cols) AS c
   CROSS JOIN unnest(ARRAY['INSERT', 'UPDATE']) AS p
   WHERE has_column_privilege('authenticated', 'public.trainers', c, p);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'trainers の authenticated が予約の設定の列を書ける: %。'
                    '別の付与者や PUBLIC への GRANT が残っていないか確かめる', v_bad;
  END IF;

  -- (d) service_role は読み書きできる（Web の API）
  SELECT string_agg(format('%s（%s）', c, p), ', ')
    INTO v_bad
    FROM unnest(v_cols) AS c
   CROSS JOIN unnest(ARRAY['SELECT', 'UPDATE']) AS p
   WHERE NOT has_column_privilege('service_role', 'public.trainers', c, p);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'trainers の service_role が予約の設定の列を読み書きできない: %', v_bad;
  END IF;
END $$;
