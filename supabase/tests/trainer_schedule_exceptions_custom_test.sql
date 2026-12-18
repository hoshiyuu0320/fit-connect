-- =============================================================================
-- trainer_schedule_exceptions の kind = 'custom'（その日だけの稼働）テスト
-- （#148 / 20261218000200_trainer_schedule_exceptions_custom.sql）
--
-- 流し方（FIT-CONNECT リポジトリルートから。ローカル Supabase スタック起動中）:
--   bash supabase/tests/run_all.sh supabase/tests/trainer_schedule_exceptions_custom_test.sql
--   または
--   docker exec -i supabase_db_fit-connect psql -U postgres -d postgres \
--     -v ON_ERROR_STOP=1 -f - < supabase/tests/trainer_schedule_exceptions_custom_test.sql
--
-- - すべて通ったときだけ、最後の行に「ALL TRAINER SCHEDULE EXCEPTIONS CUSTOM TESTS PASSED」が出る
-- - 期待と違えば RAISE EXCEPTION 'FAIL: ...' で止まる
-- - 試験データは BEGIN...ROLLBACK の中で作る。DB には何も残らない
-- - Seed のデータと混ざらないよう、件数は試験用のトレーナー（T1 / T2）の行に絞って数える
--
-- 試験データ（postgres として投入）:
--   trainer T1: 14800000-1218-4000-8002-000000000001
--   trainer T2: 14800000-1218-4000-8002-000000000002（他人のトレーナー）
--   client  C1: 14800000-1218-4000-8002-000000000011（T1 の顧客）
--   client  C2: 14800000-1218-4000-8002-000000000012（T2 の顧客）
--   T2 の custom: 14800000-1218-4000-8002-000000000031（2027-02-02 10:00-12:00）
--
-- 検証ケース:
--   (a) カタログ: kind_check / time_range_check / custom_has_times があり検証済み
--   (b) T1: custom の時間帯（09:00-12:00 と 00:00-24:00）を入れられる
--   (c) T1: 終日の custom（NULL / NULL）は trainer_schedule_exceptions_custom_has_times で拒否。
--       既存の時間帯の行を custom のまま終日に UPDATE するのも拒否
--   (d) 未知の kind（'busy'・空文字）は trainer_schedule_exceptions_kind_check で拒否
--   (e) off の終日（NULL / NULL）は今までどおり入れられる。off の時間帯も入れられる
--   (f) custom の start >= end は trainer_schedule_exceptions_time_range_check で拒否
--   (g) RLS: T1 は T2 の custom を INSERT できない（42501）、T2 の custom は見えない
--   (h) RLS: 顧客 C1 は T1 の custom を読める（T2 のものは見えない）。custom を INSERT できない
--   (i) RLS: 顧客 C2 は T2 の custom を読める（T1 のものは見えない）
-- =============================================================================

\set ON_ERROR_STOP on

BEGIN;

-- -----------------------------------------------------------------------------
-- 試験データ（postgres として実行。RLS を通らない）
-- -----------------------------------------------------------------------------
\echo '--- setup: 試験データ作成 (trainer T1・T2 / client C1・C2)'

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
    ('14800000-1218-4000-8002-000000000001', 'sched-custom-t1@example.com'),
    ('14800000-1218-4000-8002-000000000002', 'sched-custom-t2@example.com'),
    ('14800000-1218-4000-8002-000000000011', 'sched-custom-c1@example.com'),
    ('14800000-1218-4000-8002-000000000012', 'sched-custom-c2@example.com')
  ) AS v(id, email);

INSERT INTO public.trainers (id, name, email) VALUES
  ('14800000-1218-4000-8002-000000000001', 'カスタム例外テスト T1', 'sched-custom-t1@example.com'),
  ('14800000-1218-4000-8002-000000000002', 'カスタム例外テスト T2', 'sched-custom-t2@example.com');

INSERT INTO public.clients (client_id, name, trainer_id) VALUES
  ('14800000-1218-4000-8002-000000000011', 'カスタム例外テスト顧客C1',
   '14800000-1218-4000-8002-000000000001'),
  ('14800000-1218-4000-8002-000000000012', 'カスタム例外テスト顧客C2',
   '14800000-1218-4000-8002-000000000002');

INSERT INTO public.trainer_schedule_exceptions (id, trainer_id, exception_date, start_time, end_time, kind) VALUES
  ('14800000-1218-4000-8002-000000000031', '14800000-1218-4000-8002-000000000002',
   DATE '2027-02-02', '10:00', '12:00', 'custom');

-- -----------------------------------------------------------------------------
-- (a) カタログ
-- -----------------------------------------------------------------------------
\echo '--- case a: CHECK 制約'

DO $$
DECLARE
  v_bad text;
BEGIN
  SELECT string_agg(n, ', ')
    INTO v_bad
    FROM unnest(ARRAY['trainer_schedule_exceptions_kind_check',
                      'trainer_schedule_exceptions_time_range_check',
                      'trainer_schedule_exceptions_custom_has_times']) AS n
   WHERE NOT EXISTS (
     SELECT 1 FROM pg_constraint con
      WHERE con.conrelid = 'public.trainer_schedule_exceptions'::regclass
        AND con.conname = n AND con.contype = 'c' AND con.convalidated);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'FAIL: trainer_schedule_exceptions の CHECK 制約が無いか未検証: %', v_bad;
  END IF;
  RAISE NOTICE 'OK: kind_check / time_range_check / custom_has_times がある';
END $$;

-- -----------------------------------------------------------------------------
-- ここから T1（authenticated）
-- -----------------------------------------------------------------------------
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{"sub":"14800000-1218-4000-8002-000000000001","role":"authenticated"}';
SET LOCAL request.jwt.claim.sub = '14800000-1218-4000-8002-000000000001';

-- (b) custom の時間帯
\echo '--- case b: T1 が custom の時間帯を入れられること'

DO $$
DECLARE cnt int;
BEGIN
  IF auth.uid() IS DISTINCT FROM '14800000-1218-4000-8002-000000000001'::uuid THEN
    RAISE EXCEPTION 'FAIL: 前提崩れ — auth.uid() が T1 でない（%）', auth.uid();
  END IF;

  INSERT INTO public.trainer_schedule_exceptions (trainer_id, exception_date, start_time, end_time, kind) VALUES
    ('14800000-1218-4000-8002-000000000001', DATE '2027-02-01', '09:00', '12:00', 'custom'),
    ('14800000-1218-4000-8002-000000000001', DATE '2027-02-03', '00:00', '24:00', 'custom');

  SELECT count(*) INTO cnt FROM public.trainer_schedule_exceptions
   WHERE trainer_id = '14800000-1218-4000-8002-000000000001' AND kind = 'custom';
  IF cnt <> 2 THEN
    RAISE EXCEPTION 'FAIL: T1 の custom が % 行（期待 2 行）', cnt;
  END IF;
  RAISE NOTICE 'OK: custom の時間帯（09:00-12:00、終日稼働の 00:00-24:00）を入れられる';
END $$;

-- (c) 終日の custom の拒否
\echo '--- case c: 終日の custom が拒否されること'

DO $$
DECLARE v_con text;
BEGIN
  BEGIN
    INSERT INTO public.trainer_schedule_exceptions (trainer_id, exception_date, kind) VALUES
      ('14800000-1218-4000-8002-000000000001', DATE '2027-02-04', 'custom');
    RAISE EXCEPTION 'FAIL: 終日の custom を入れられた（期待: 拒否）';
  EXCEPTION WHEN check_violation THEN
    GET STACKED DIAGNOSTICS v_con = CONSTRAINT_NAME;
    IF v_con IS DISTINCT FROM 'trainer_schedule_exceptions_custom_has_times' THEN
      RAISE EXCEPTION 'FAIL: 終日の custom が想定と違う制約 % で拒否された', v_con;
    END IF;
  END;

  BEGIN
    UPDATE public.trainer_schedule_exceptions SET start_time = NULL, end_time = NULL
     WHERE trainer_id = '14800000-1218-4000-8002-000000000001'
       AND exception_date = DATE '2027-02-01';
    RAISE EXCEPTION 'FAIL: custom を終日に UPDATE できた（期待: 拒否）';
  EXCEPTION WHEN check_violation THEN
    GET STACKED DIAGNOSTICS v_con = CONSTRAINT_NAME;
    IF v_con IS DISTINCT FROM 'trainer_schedule_exceptions_custom_has_times' THEN
      RAISE EXCEPTION 'FAIL: custom の終日への UPDATE が想定と違う制約 % で拒否された', v_con;
    END IF;
  END;
  RAISE NOTICE 'OK: 終日の custom は INSERT / UPDATE とも trainer_schedule_exceptions_custom_has_times で拒否';
END $$;

-- (d) 未知の kind の拒否
\echo '--- case d: 未知の kind が拒否されること'

DO $$
DECLARE
  k     text;
  v_con text;
BEGIN
  FOREACH k IN ARRAY ARRAY['busy', '', 'OFF', 'Custom'] LOOP
    BEGIN
      INSERT INTO public.trainer_schedule_exceptions (trainer_id, exception_date, start_time, end_time, kind) VALUES
        ('14800000-1218-4000-8002-000000000001', DATE '2027-02-05', '10:00', '12:00', k);
      RAISE EXCEPTION 'FAIL: kind = "%" の例外を入れられた（期待: 拒否）', k;
    EXCEPTION WHEN check_violation THEN
      GET STACKED DIAGNOSTICS v_con = CONSTRAINT_NAME;
      IF v_con IS DISTINCT FROM 'trainer_schedule_exceptions_kind_check' THEN
        RAISE EXCEPTION 'FAIL: kind = "%" が想定と違う制約 % で拒否された', k, v_con;
      END IF;
    END;
  END LOOP;
  RAISE NOTICE 'OK: 未知の kind は trainer_schedule_exceptions_kind_check で拒否';
END $$;

-- (e) off は今までどおり
\echo '--- case e: off の終日・時間帯を今までどおり入れられること'

DO $$
DECLARE cnt int;
BEGIN
  INSERT INTO public.trainer_schedule_exceptions (trainer_id, exception_date) VALUES
    ('14800000-1218-4000-8002-000000000001', DATE '2027-02-06');
  INSERT INTO public.trainer_schedule_exceptions (trainer_id, exception_date, start_time, end_time, kind) VALUES
    ('14800000-1218-4000-8002-000000000001', DATE '2027-02-01', '13:00', '15:00', 'off');

  SELECT count(*) INTO cnt FROM public.trainer_schedule_exceptions
   WHERE trainer_id = '14800000-1218-4000-8002-000000000001' AND kind = 'off';
  IF cnt <> 2 THEN
    RAISE EXCEPTION 'FAIL: T1 の off が % 行（期待 2 行）', cnt;
  END IF;
  RAISE NOTICE 'OK: off の終日（NULL / NULL、kind の既定値）と時間帯を入れられる。同じ日に custom と off を並べられる';
END $$;

-- (f) custom の start >= end の拒否
\echo '--- case f: custom の start >= end が拒否されること'

DO $$
DECLARE
  r     record;
  v_con text;
BEGIN
  FOR r IN SELECT * FROM (VALUES ('12:00'::time, '12:00'::time), ('18:00'::time, '09:00'::time)) AS t(s, e) LOOP
    BEGIN
      INSERT INTO public.trainer_schedule_exceptions (trainer_id, exception_date, start_time, end_time, kind) VALUES
        ('14800000-1218-4000-8002-000000000001', DATE '2027-02-07', r.s, r.e, 'custom');
      RAISE EXCEPTION 'FAIL: custom に % - % を入れられた（期待: 拒否）', r.s, r.e;
    EXCEPTION WHEN check_violation THEN
      GET STACKED DIAGNOSTICS v_con = CONSTRAINT_NAME;
      IF v_con IS DISTINCT FROM 'trainer_schedule_exceptions_time_range_check' THEN
        RAISE EXCEPTION 'FAIL: custom の % - % が想定と違う制約 % で拒否された', r.s, r.e, v_con;
      END IF;
    END;
  END LOOP;
  RAISE NOTICE 'OK: custom の start >= end は trainer_schedule_exceptions_time_range_check で拒否';
END $$;

-- (g) T1 は T2 の custom に触れない
\echo '--- case g: T1 が T2 の custom を入れられない・見えないこと'

DO $$
DECLARE cnt int;
BEGIN
  BEGIN
    INSERT INTO public.trainer_schedule_exceptions (trainer_id, exception_date, start_time, end_time, kind) VALUES
      ('14800000-1218-4000-8002-000000000002', DATE '2027-02-08', '10:00', '12:00', 'custom');
    RAISE EXCEPTION 'FAIL: T1 が T2 の custom を INSERT できた';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;

  SELECT count(*) INTO cnt FROM public.trainer_schedule_exceptions
   WHERE trainer_id = '14800000-1218-4000-8002-000000000002';
  IF cnt <> 0 THEN
    RAISE EXCEPTION 'FAIL: T1 に T2 の例外が % 行見える（期待 0 行）', cnt;
  END IF;
  RAISE NOTICE 'OK: T1 は T2 の custom を INSERT できず（RLS）、見えない';
END $$;

-- -----------------------------------------------------------------------------
-- (h) 顧客 C1
-- -----------------------------------------------------------------------------
\echo '--- case h: 顧客 C1 が T1 の custom を読めること'

SET LOCAL request.jwt.claims = '{"sub":"14800000-1218-4000-8002-000000000011","role":"authenticated"}';
SET LOCAL request.jwt.claim.sub = '14800000-1218-4000-8002-000000000011';

DO $$
DECLARE cnt int;
BEGIN
  SELECT count(*) INTO cnt FROM public.trainer_schedule_exceptions
   WHERE trainer_id = '14800000-1218-4000-8002-000000000001' AND kind = 'custom';
  IF cnt <> 2 THEN
    RAISE EXCEPTION 'FAIL: C1 に見える T1 の custom が % 行（期待 2 行）', cnt;
  END IF;
  SELECT count(*) INTO cnt FROM public.trainer_schedule_exceptions
   WHERE trainer_id = '14800000-1218-4000-8002-000000000002';
  IF cnt <> 0 THEN
    RAISE EXCEPTION 'FAIL: C1 に T2 の例外が % 行見える（期待 0 行）', cnt;
  END IF;

  BEGIN
    INSERT INTO public.trainer_schedule_exceptions (trainer_id, exception_date, start_time, end_time, kind) VALUES
      ('14800000-1218-4000-8002-000000000001', DATE '2027-02-09', '10:00', '12:00', 'custom');
    RAISE EXCEPTION 'FAIL: C1 が T1 の custom を INSERT できた';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  RAISE NOTICE 'OK: C1 は T1 の custom だけ読め、custom を書けない';
END $$;

-- (i) 顧客 C2
\echo '--- case i: 顧客 C2 が T2 の custom だけ読めること'

SET LOCAL request.jwt.claims = '{"sub":"14800000-1218-4000-8002-000000000012","role":"authenticated"}';
SET LOCAL request.jwt.claim.sub = '14800000-1218-4000-8002-000000000012';

DO $$
DECLARE cnt int;
BEGIN
  SELECT count(*) INTO cnt FROM public.trainer_schedule_exceptions
   WHERE id = '14800000-1218-4000-8002-000000000031' AND kind = 'custom';
  IF cnt <> 1 THEN
    RAISE EXCEPTION 'FAIL: C2 に T2 の custom が % 行見える（期待 1 行）', cnt;
  END IF;
  SELECT count(*) INTO cnt FROM public.trainer_schedule_exceptions
   WHERE trainer_id = '14800000-1218-4000-8002-000000000001';
  IF cnt <> 0 THEN
    RAISE EXCEPTION 'FAIL: C2 に T1 の例外が % 行見える（期待 0 行）', cnt;
  END IF;
  RAISE NOTICE 'OK: C2 は T2 の custom だけ読める';
END $$;

RESET ROLE;

ROLLBACK;

\echo ''
\echo 'ALL TRAINER SCHEDULE EXCEPTIONS CUSTOM TESTS PASSED'
