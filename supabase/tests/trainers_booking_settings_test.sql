-- =============================================================================
-- trainers の予約の設定の列のテスト（#148 / 20261218000300_trainers_booking_settings.sql）
--
-- 流し方（FIT-CONNECT リポジトリルートから。ローカル Supabase スタック起動中）:
--   bash supabase/tests/run_all.sh supabase/tests/trainers_booking_settings_test.sql
--   または
--   docker exec -i supabase_db_fit-connect psql -U postgres -d postgres \
--     -v ON_ERROR_STOP=1 -f - < supabase/tests/trainers_booking_settings_test.sql
--
-- - すべて通ったときだけ、最後の行に「ALL TRAINERS BOOKING SETTINGS TESTS PASSED」が出る
-- - 期待と違えば RAISE EXCEPTION 'FAIL: ...' で止まる
-- - 試験データは BEGIN...ROLLBACK の中で作る。DB には何も残らない
--
-- 試験データ（postgres として投入）:
--   trainer T1: 14800000-1218-4000-8003-000000000001
--   trainer T2: 14800000-1218-4000-8003-000000000002（他人のトレーナー）
--   client  C1: 14800000-1218-4000-8003-000000000011（T1 の顧客）
--
-- 検証ケース:
--   (a) カタログ: 4 列が integer NOT NULL で既定値が 60 / 0 / 24 / 4。CHECK 4 本が検証済み
--   (b) 列を指定せずに入れた行は既定値になる
--   (c) CHECK: 許す値は通り、許さない値（NULL を含む）は名前どおりの制約で拒否される
--   (d) 権限: anon は 4 列を読めない・書けない。authenticated は読めるが INSERT / UPDATE できない。
--       service_role は読み書きできる
--   (e) T1（authenticated）: 自分の行の 4 列を読める。UPDATE は 42501（列の権限なし）
--   (f) 顧客 C1: 担当トレーナー T1 の 4 列を読める。T2 の行は見えない
--   (g) anon: 4 列を選ぶと 42501
--   (h) service_role: 4 列を UPDATE できる（Web の API と同じ）
-- =============================================================================

\set ON_ERROR_STOP on

BEGIN;

-- -----------------------------------------------------------------------------
-- 試験データ（postgres として実行。RLS を通らない）
-- -----------------------------------------------------------------------------
\echo '--- setup: 試験データ作成 (trainer T1・T2 / client C1)'

INSERT INTO auth.users (
  id, instance_id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at,
  raw_app_meta_data, raw_user_meta_data,
  confirmation_token, email_change, email_change_token_new, recovery_token
)
SELECT v.id::uuid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
       v.email, 'x', now(), now(), now(),
       '{"provider":"email","providers":["email"]}', '{}', '', '', '', ''
  FROM (VALUES
    ('14800000-1218-4000-8003-000000000001', 'booking-settings-t1@example.com'),
    ('14800000-1218-4000-8003-000000000002', 'booking-settings-t2@example.com'),
    ('14800000-1218-4000-8003-000000000011', 'booking-settings-c1@example.com')
  ) AS v(id, email);

INSERT INTO public.trainers (id, name, email) VALUES
  ('14800000-1218-4000-8003-000000000001', '予約設定テスト T1', 'booking-settings-t1@example.com'),
  ('14800000-1218-4000-8003-000000000002', '予約設定テスト T2', 'booking-settings-t2@example.com');

INSERT INTO public.clients (client_id, name, trainer_id) VALUES
  ('14800000-1218-4000-8003-000000000011', '予約設定テスト顧客C1',
   '14800000-1218-4000-8003-000000000001');

-- -----------------------------------------------------------------------------
-- (a) カタログ
-- -----------------------------------------------------------------------------
\echo '--- case a: 列の型・NOT NULL・既定値・CHECK'

DO $$
DECLARE
  r     record;
  v_bad text;
BEGIN
  FOR r IN SELECT * FROM (VALUES
      ('booking_session_minutes', '60'),
      ('booking_buffer_minutes', '0'),
      ('booking_cancel_deadline_hours', '24'),
      ('booking_window_weeks', '4')
    ) AS t(col, def)
  LOOP
    IF NOT EXISTS (
      SELECT 1
        FROM pg_attribute a
        JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
       WHERE a.attrelid = 'public.trainers'::regclass
         AND a.attname = r.col
         AND NOT a.attisdropped
         AND a.atttypid = 'integer'::regtype
         AND a.attnotnull
         AND pg_get_expr(d.adbin, d.adrelid) = r.def
    ) THEN
      RAISE EXCEPTION 'FAIL: trainers.% が integer NOT NULL DEFAULT % になっていない', r.col, r.def;
    END IF;
  END LOOP;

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
    RAISE EXCEPTION 'FAIL: trainers の予約の設定の CHECK が無いか未検証: %', v_bad;
  END IF;
  RAISE NOTICE 'OK: 4 列が integer NOT NULL DEFAULT 60 / 0 / 24 / 4。CHECK 4 本あり';
END $$;

-- -----------------------------------------------------------------------------
-- (b) 既定値
-- -----------------------------------------------------------------------------
\echo '--- case b: 列を指定せずに入れた行は既定値になること'

DO $$
DECLARE r record;
BEGIN
  SELECT booking_session_minutes, booking_buffer_minutes,
         booking_cancel_deadline_hours, booking_window_weeks
    INTO r
    FROM public.trainers
   WHERE id = '14800000-1218-4000-8003-000000000001';
  IF (r.booking_session_minutes, r.booking_buffer_minutes,
      r.booking_cancel_deadline_hours, r.booking_window_weeks)
     IS DISTINCT FROM (60, 0, 24, 4) THEN
    RAISE EXCEPTION 'FAIL: T1 の予約の設定が (%, %, %, %)（期待 (60, 0, 24, 4)）',
      r.booking_session_minutes, r.booking_buffer_minutes,
      r.booking_cancel_deadline_hours, r.booking_window_weeks;
  END IF;
  RAISE NOTICE 'OK: 既定値は (60, 0, 24, 4)';
END $$;

-- -----------------------------------------------------------------------------
-- (c) CHECK（postgres で UPDATE。RLS・列の権限を通らないので制約だけを見る）
-- -----------------------------------------------------------------------------
\echo '--- case c: 許す値は通り、許さない値は名前どおりの制約で拒否されること'

DO $$
DECLARE
  r      record;
  v      int;
  v_con  text;
BEGIN
  -- 許す値
  FOR r IN SELECT * FROM (VALUES
      ('booking_session_minutes',       ARRAY[30, 45, 60, 90, 120]),
      ('booking_buffer_minutes',        ARRAY[0, 5, 10, 15, 30]),
      ('booking_cancel_deadline_hours', ARRAY[12, 24, 48, 72]),
      ('booking_window_weeks',          ARRAY[1, 4, 8, 12])
    ) AS t(col, vals)
  LOOP
    FOREACH v IN ARRAY r.vals LOOP
      EXECUTE format('UPDATE public.trainers SET %I = $1 WHERE id = $2', r.col)
        USING v, '14800000-1218-4000-8003-000000000002'::uuid;
    END LOOP;
  END LOOP;

  -- 許さない値
  FOR r IN SELECT * FROM (VALUES
      ('booking_session_minutes',       ARRAY[0, 15, 50, 61, 180, -60],  'trainers_booking_session_minutes_check'),
      ('booking_buffer_minutes',        ARRAY[-5, 1, 20, 45, 60],        'trainers_booking_buffer_minutes_check'),
      ('booking_cancel_deadline_hours', ARRAY[0, 1, 6, 36, 96],          'trainers_booking_cancel_deadline_hours_check'),
      ('booking_window_weeks',          ARRAY[0, -1, 13, 52],            'trainers_booking_window_weeks_check')
    ) AS t(col, vals, con)
  LOOP
    FOREACH v IN ARRAY r.vals LOOP
      BEGIN
        EXECUTE format('UPDATE public.trainers SET %I = $1 WHERE id = $2', r.col)
          USING v, '14800000-1218-4000-8003-000000000002'::uuid;
        RAISE EXCEPTION 'FAIL: trainers.% = % を入れられた（期待: 拒否）', r.col, v;
      EXCEPTION WHEN check_violation THEN
        GET STACKED DIAGNOSTICS v_con = CONSTRAINT_NAME;
        IF v_con IS DISTINCT FROM r.con THEN
          RAISE EXCEPTION 'FAIL: trainers.% = % が想定と違う制約 % で拒否された（期待 %）', r.col, v, v_con, r.con;
        END IF;
      END;
    END LOOP;

    -- NULL は NOT NULL で拒否
    BEGIN
      EXECUTE format('UPDATE public.trainers SET %I = NULL WHERE id = $1', r.col)
        USING '14800000-1218-4000-8003-000000000002'::uuid;
      RAISE EXCEPTION 'FAIL: trainers.% = NULL を入れられた（期待: 拒否）', r.col;
    EXCEPTION WHEN not_null_violation THEN
      NULL;
    END;
  END LOOP;
  RAISE NOTICE 'OK: 許す値は通り、許さない値・NULL は拒否';
END $$;

-- -----------------------------------------------------------------------------
-- (d) 権限（カタログ）
-- -----------------------------------------------------------------------------
\echo '--- case d: anon / authenticated / service_role の列の権限'

DO $$
DECLARE
  v_cols text[] := ARRAY['booking_session_minutes', 'booking_buffer_minutes',
                         'booking_cancel_deadline_hours', 'booking_window_weeks'];
  v_bad  text;
BEGIN
  SELECT string_agg(format('%s（%s）', c, p), ', ')
    INTO v_bad
    FROM unnest(v_cols) AS c
   CROSS JOIN unnest(ARRAY['SELECT', 'INSERT', 'UPDATE', 'REFERENCES']) AS p
   WHERE has_column_privilege('anon', 'public.trainers', c, p);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'FAIL: anon が予約の設定の列の権限を持っている: %', v_bad;
  END IF;

  SELECT string_agg(c, ', ')
    INTO v_bad
    FROM unnest(v_cols) AS c
   WHERE NOT has_column_privilege('authenticated', 'public.trainers', c, 'SELECT');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'FAIL: authenticated が予約の設定の列を読めない: %', v_bad;
  END IF;

  SELECT string_agg(format('%s（%s）', c, p), ', ')
    INTO v_bad
    FROM unnest(v_cols) AS c
   CROSS JOIN unnest(ARRAY['INSERT', 'UPDATE']) AS p
   WHERE has_column_privilege('authenticated', 'public.trainers', c, p);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'FAIL: authenticated が予約の設定の列を書ける: %', v_bad;
  END IF;

  SELECT string_agg(format('%s（%s）', c, p), ', ')
    INTO v_bad
    FROM unnest(v_cols) AS c
   CROSS JOIN unnest(ARRAY['SELECT', 'UPDATE']) AS p
   WHERE NOT has_column_privilege('service_role', 'public.trainers', c, p);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'FAIL: service_role が予約の設定の列を読み書きできない: %', v_bad;
  END IF;
  RAISE NOTICE 'OK: anon は権限なし、authenticated は SELECT だけ、service_role は読み書きできる';
END $$;

-- -----------------------------------------------------------------------------
-- (e) T1（authenticated）
-- -----------------------------------------------------------------------------
\echo '--- case e: T1 が自分の設定を読めるが UPDATE できないこと'

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{"sub":"14800000-1218-4000-8003-000000000001","role":"authenticated"}';
SET LOCAL request.jwt.claim.sub = '14800000-1218-4000-8003-000000000001';

DO $$
DECLARE
  v int;
BEGIN
  IF auth.uid() IS DISTINCT FROM '14800000-1218-4000-8003-000000000001'::uuid THEN
    RAISE EXCEPTION 'FAIL: 前提崩れ — auth.uid() が T1 でない（%）', auth.uid();
  END IF;

  SELECT booking_session_minutes INTO v FROM public.trainers
   WHERE id = '14800000-1218-4000-8003-000000000001';
  IF v IS DISTINCT FROM 60 THEN
    RAISE EXCEPTION 'FAIL: T1 が読んだ自分の booking_session_minutes が %（期待 60）', v;
  END IF;

  BEGIN
    UPDATE public.trainers SET booking_session_minutes = 90
     WHERE id = '14800000-1218-4000-8003-000000000001';
    RAISE EXCEPTION 'FAIL: T1 が booking_session_minutes を直接 UPDATE できた（期待: 42501）';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;

  BEGIN
    UPDATE public.trainers SET booking_buffer_minutes = 15, booking_cancel_deadline_hours = 48
     WHERE id = '14800000-1218-4000-8003-000000000001';
    RAISE EXCEPTION 'FAIL: T1 が booking_buffer_minutes / booking_cancel_deadline_hours を直接 UPDATE できた';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  RAISE NOTICE 'OK: T1 は自分の設定を読めるが、直接の UPDATE は 42501';
END $$;

-- -----------------------------------------------------------------------------
-- (f) 顧客 C1
-- -----------------------------------------------------------------------------
\echo '--- case f: 顧客 C1 が担当トレーナーの設定を読めること'

SET LOCAL request.jwt.claims = '{"sub":"14800000-1218-4000-8003-000000000011","role":"authenticated"}';
SET LOCAL request.jwt.claim.sub = '14800000-1218-4000-8003-000000000011';

DO $$
DECLARE
  r   record;
  cnt int;
BEGIN
  SELECT booking_session_minutes, booking_buffer_minutes,
         booking_cancel_deadline_hours, booking_window_weeks
    INTO r
    FROM public.trainers
   WHERE id = '14800000-1218-4000-8003-000000000001';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FAIL: C1 に担当トレーナー T1 の行が見えない';
  END IF;
  IF (r.booking_session_minutes, r.booking_buffer_minutes,
      r.booking_cancel_deadline_hours, r.booking_window_weeks)
     IS DISTINCT FROM (60, 0, 24, 4) THEN
    RAISE EXCEPTION 'FAIL: C1 が読んだ T1 の設定が (%, %, %, %)（期待 (60, 0, 24, 4)）',
      r.booking_session_minutes, r.booking_buffer_minutes,
      r.booking_cancel_deadline_hours, r.booking_window_weeks;
  END IF;

  SELECT count(*) INTO cnt FROM public.trainers
   WHERE id = '14800000-1218-4000-8003-000000000002';
  IF cnt <> 0 THEN
    RAISE EXCEPTION 'FAIL: C1 に担当でない T2 の行が見える';
  END IF;

  BEGIN
    UPDATE public.trainers SET booking_session_minutes = 30
     WHERE id = '14800000-1218-4000-8003-000000000001';
    RAISE EXCEPTION 'FAIL: C1 が T1 の booking_session_minutes を UPDATE できた';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  RAISE NOTICE 'OK: C1 は担当トレーナー T1 の設定を読め、T2 は見えず、書けない';
END $$;

-- -----------------------------------------------------------------------------
-- (g) anon
-- -----------------------------------------------------------------------------
\echo '--- case g: anon は予約の設定の列を読めないこと'

RESET ROLE;
SET LOCAL ROLE anon;
SET LOCAL request.jwt.claims = '';
SET LOCAL request.jwt.claim.sub = '';

DO $$
DECLARE
  c text;
  v int;
BEGIN
  FOREACH c IN ARRAY ARRAY['booking_session_minutes', 'booking_buffer_minutes',
                           'booking_cancel_deadline_hours', 'booking_window_weeks'] LOOP
    BEGIN
      EXECUTE format('SELECT %I FROM public.trainers WHERE id = $1', c)
         INTO v USING '14800000-1218-4000-8003-000000000001'::uuid;
      RAISE EXCEPTION 'FAIL: anon が trainers.% を読めた', c;
    EXCEPTION WHEN insufficient_privilege THEN
      NULL;
    END;
  END LOOP;
  RAISE NOTICE 'OK: anon は予約の設定の列を読めない（42501）';
END $$;

-- -----------------------------------------------------------------------------
-- (h) service_role（Web の API と同じ）
-- -----------------------------------------------------------------------------
\echo '--- case h: service_role が設定を UPDATE できること'

RESET ROLE;
SET LOCAL ROLE service_role;

DO $$
DECLARE
  r   record;
  cnt int;
BEGIN
  UPDATE public.trainers
     SET booking_session_minutes = 90,
         booking_buffer_minutes = 15,
         booking_cancel_deadline_hours = 48
   WHERE id = '14800000-1218-4000-8003-000000000001';
  GET DIAGNOSTICS cnt = ROW_COUNT;
  IF cnt <> 1 THEN
    RAISE EXCEPTION 'FAIL: service_role の UPDATE が % 行（期待 1 行）', cnt;
  END IF;

  SELECT booking_session_minutes, booking_buffer_minutes, booking_cancel_deadline_hours
    INTO r
    FROM public.trainers
   WHERE id = '14800000-1218-4000-8003-000000000001';
  IF (r.booking_session_minutes, r.booking_buffer_minutes, r.booking_cancel_deadline_hours)
     IS DISTINCT FROM (90, 15, 48) THEN
    RAISE EXCEPTION 'FAIL: service_role の UPDATE 後の値が (%, %, %)（期待 (90, 15, 48)）',
      r.booking_session_minutes, r.booking_buffer_minutes, r.booking_cancel_deadline_hours;
  END IF;
  RAISE NOTICE 'OK: service_role は予約の設定を UPDATE できる';
END $$;

RESET ROLE;

ROLLBACK;

\echo ''
\echo 'ALL TRAINERS BOOKING SETTINGS TESTS PASSED'
