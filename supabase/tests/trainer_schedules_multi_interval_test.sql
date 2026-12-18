-- =============================================================================
-- trainer_schedules の複数区間 + trainer_schedule_exceptions（日付単位の休み）テスト
-- （#148 フェーズA / 20261218000000_trainer_schedules_multi_interval.sql
--   + 20261218000100_create_trainer_schedule_exceptions.sql）
--
-- 流し方（FIT-CONNECT リポジトリルートから。ローカル Supabase スタック起動中）:
--   bash supabase/tests/run_all.sh supabase/tests/trainer_schedules_multi_interval_test.sql
--   または
--   docker exec -i supabase_db_fit-connect psql -U postgres -d postgres \
--     -v ON_ERROR_STOP=1 -f - < supabase/tests/trainer_schedules_multi_interval_test.sql
--
-- - すべて通ったときだけ、最後の行に「ALL TRAINER SCHEDULES MULTI INTERVAL TESTS PASSED」が出る
-- - 期待と違えば RAISE EXCEPTION 'FAIL: ...' で止まる
-- - 試験データは BEGIN...ROLLBACK の中で作る。DB には何も残らない
-- - Seed のデータと混ざらないよう、件数は試験用のトレーナー（T1 / T2）の行に絞って数える
--
-- 試験データ（postgres として投入）:
--   trainer T1: 14800000-1218-4000-8000-000000000001
--   trainer T2: 14800000-1218-4000-8000-000000000002（他人のトレーナー）
--   client  C1: 14800000-1218-4000-8000-000000000011（T1 の顧客）
--   client  C2: 14800000-1218-4000-8000-000000000012（T2 の顧客）
--   T2 の schedule  : 14800000-1218-4000-8000-000000000021
--   T2 の exception : 14800000-1218-4000-8000-000000000031（終日）
--   T1 の exception : 14800000-1218-4000-8000-000000000032（updated_at を過去にしておく）
--
-- 検証ケース:
--   (a) カタログ: UNIQUE (trainer_id, day_of_week) が無い / trainer_schedules_start_before_end と
--       索引がある / 例外の表の制約・索引・updated_at トリガー・RLS・anon の権限なし
--   (b) T1: 同じ曜日に 2 区間（09:00-12:00 と 15:00-24:00）を入れられる
--   (c) T1: trainer_schedules の start >= end は trainer_schedules_start_before_end で拒否
--   (d) T1: 例外の終日（NULL / NULL）と時間帯（10:00-24:00）を入れられる
--   (e) 例外の片方だけ NULL・start >= end は trainer_schedule_exceptions_time_range_check で拒否
--   (f) 例外の kind が未知の値（'busy'）は trainer_schedule_exceptions_kind_check で拒否
--       （'custom' は 20261218000200 で足した。custom の確認は trainer_schedule_exceptions_custom_test.sql）
--   (g) T1: 自分の例外を読める・更新できる（updated_at が now() になる）・削除できる。
--       trainer_id を T2 に付け替える UPDATE は拒否（WITH CHECK）
--   (h) T1: T2 の例外は見えない・書けない（INSERT は拒否、UPDATE / DELETE は 0 行）
--   (i) 顧客 C1: T1 の例外と稼働時間は見え、T2 のものは見えない。例外は書けない
--   (j) 顧客 C2: T2 のものだけ見え、T1 のものは見えない
--   (k) anon: 例外の表は権限エラー（42501）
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
    ('14800000-1218-4000-8000-000000000001', 'sched-test-t1@example.com'),
    ('14800000-1218-4000-8000-000000000002', 'sched-test-t2@example.com'),
    ('14800000-1218-4000-8000-000000000011', 'sched-test-c1@example.com'),
    ('14800000-1218-4000-8000-000000000012', 'sched-test-c2@example.com')
  ) AS v(id, email);

INSERT INTO public.trainers (id, name, email) VALUES
  ('14800000-1218-4000-8000-000000000001', 'スケジュールテスト T1', 'sched-test-t1@example.com'),
  ('14800000-1218-4000-8000-000000000002', 'スケジュールテスト T2', 'sched-test-t2@example.com');

INSERT INTO public.clients (client_id, name, trainer_id) VALUES
  ('14800000-1218-4000-8000-000000000011', 'スケジュールテスト顧客C1',
   '14800000-1218-4000-8000-000000000001'),
  ('14800000-1218-4000-8000-000000000012', 'スケジュールテスト顧客C2',
   '14800000-1218-4000-8000-000000000002');

INSERT INTO public.trainer_schedules (id, trainer_id, day_of_week, start_time, end_time) VALUES
  ('14800000-1218-4000-8000-000000000021', '14800000-1218-4000-8000-000000000002',
   2, '10:00', '19:00');

INSERT INTO public.trainer_schedule_exceptions (id, trainer_id, exception_date, updated_at) VALUES
  ('14800000-1218-4000-8000-000000000031', '14800000-1218-4000-8000-000000000002',
   DATE '2027-01-05', now() - interval '1 day'),
  ('14800000-1218-4000-8000-000000000032', '14800000-1218-4000-8000-000000000001',
   DATE '2027-01-06', now() - interval '1 day');

-- -----------------------------------------------------------------------------
-- (a) カタログ
-- -----------------------------------------------------------------------------
\echo '--- case a: 制約・索引・トリガー・RLS・権限'

DO $$
DECLARE
  v_validated boolean;
  v_bad       text;
BEGIN
  -- UNIQUE (trainer_id, day_of_week) が無い（列の組で探す）
  IF EXISTS (
    SELECT 1
      FROM pg_constraint con
     WHERE con.conrelid = 'public.trainer_schedules'::regclass
       AND con.contype = 'u'
       AND (SELECT array_agg(a.attname::text ORDER BY a.attname)
              FROM unnest(con.conkey) AS k(attnum)
              JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.attnum)
           = ARRAY['day_of_week', 'trainer_id']
  ) THEN
    RAISE EXCEPTION 'FAIL: trainer_schedules に UNIQUE (trainer_id, day_of_week) が残っている';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_index i
     WHERE i.indrelid = 'public.trainer_schedules'::regclass
       AND i.indisunique AND NOT i.indisprimary
  ) THEN
    RAISE EXCEPTION 'FAIL: trainer_schedules に主キー以外の一意索引が残っている';
  END IF;

  SELECT con.convalidated INTO v_validated
    FROM pg_constraint con
   WHERE con.conrelid = 'public.trainer_schedules'::regclass
     AND con.conname = 'trainer_schedules_start_before_end'
     AND con.contype = 'c';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FAIL: trainer_schedules_start_before_end が無い';
  END IF;
  IF NOT v_validated THEN
    -- 既存の行に違反があると NOT VALID のまま残る（migration の仕様）。落とさずに知らせる
    RAISE NOTICE 'NOTE: trainer_schedules_start_before_end は NOT VALID（既存の行に違反がある）';
  END IF;

  IF to_regclass('public.idx_trainer_schedules_trainer_dow_start') IS NULL THEN
    RAISE EXCEPTION 'FAIL: 索引 idx_trainer_schedules_trainer_dow_start が無い';
  END IF;
  IF to_regclass('public.idx_trainer_schedule_exceptions_trainer_date') IS NULL THEN
    RAISE EXCEPTION 'FAIL: 索引 idx_trainer_schedule_exceptions_trainer_date が無い';
  END IF;

  SELECT string_agg(n, ', ')
    INTO v_bad
    FROM unnest(ARRAY['trainer_schedule_exceptions_kind_check',
                      'trainer_schedule_exceptions_time_range_check']) AS n
   WHERE NOT EXISTS (
     SELECT 1 FROM pg_constraint con
      WHERE con.conrelid = 'public.trainer_schedule_exceptions'::regclass
        AND con.conname = n AND con.contype = 'c' AND con.convalidated);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'FAIL: trainer_schedule_exceptions の CHECK 制約が無い: %', v_bad;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger tg
     WHERE tg.tgrelid = 'public.trainer_schedule_exceptions'::regclass
       AND tg.tgname = 'set_updated_at_trainer_schedule_exceptions'
       AND tg.tgfoid = 'public.update_updated_at_column()'::regprocedure
       AND tg.tgenabled = 'O'
  ) THEN
    RAISE EXCEPTION 'FAIL: set_updated_at_trainer_schedule_exceptions（update_updated_at_column）が無いか無効';
  END IF;

  IF NOT (SELECT c.relrowsecurity FROM pg_class c
           WHERE c.oid = 'public.trainer_schedule_exceptions'::regclass) THEN
    RAISE EXCEPTION 'FAIL: trainer_schedule_exceptions の RLS が無効';
  END IF;

  SELECT string_agg(u.priv, ', ')
    INTO v_bad
    FROM unnest(ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) AS u(priv)
   WHERE has_table_privilege('anon', 'public.trainer_schedule_exceptions', u.priv);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'FAIL: anon が trainer_schedule_exceptions の権限を持っている: %', v_bad;
  END IF;

  RAISE NOTICE 'OK: 制約・索引・トリガー・RLS・anon の権限が想定どおり';
END $$;

-- -----------------------------------------------------------------------------
-- ここから T1（authenticated）
-- -----------------------------------------------------------------------------
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{"sub":"14800000-1218-4000-8000-000000000001","role":"authenticated"}';
SET LOCAL request.jwt.claim.sub = '14800000-1218-4000-8000-000000000001';

-- (b) 同じ曜日に 2 区間
\echo '--- case b: T1 が同じ曜日に 2 区間を入れられること'

DO $$
DECLARE cnt int;
BEGIN
  IF auth.uid() IS DISTINCT FROM '14800000-1218-4000-8000-000000000001'::uuid THEN
    RAISE EXCEPTION 'FAIL: 前提崩れ — auth.uid() が T1 でない（%）', auth.uid();
  END IF;

  INSERT INTO public.trainer_schedules (trainer_id, day_of_week, start_time, end_time) VALUES
    ('14800000-1218-4000-8000-000000000001', 1, '09:00', '12:00'),
    ('14800000-1218-4000-8000-000000000001', 1, '15:00', '24:00');

  SELECT count(*) INTO cnt FROM public.trainer_schedules
   WHERE trainer_id = '14800000-1218-4000-8000-000000000001' AND day_of_week = 1;
  IF cnt <> 2 THEN
    RAISE EXCEPTION 'FAIL: T1 の月曜の区間が % 行（期待 2 行）', cnt;
  END IF;
  RAISE NOTICE 'OK: 同じ曜日に 2 区間（終端 24:00 を含む）を入れられる';
END $$;

-- (c) start >= end の拒否
\echo '--- case c: trainer_schedules の start >= end が拒否されること'

DO $$
DECLARE
  r     record;
  v_con text;
BEGIN
  FOR r IN SELECT * FROM (VALUES ('12:00'::time, '12:00'::time), ('13:00'::time, '10:00'::time)) AS t(s, e) LOOP
    BEGIN
      INSERT INTO public.trainer_schedules (trainer_id, day_of_week, start_time, end_time) VALUES
        ('14800000-1218-4000-8000-000000000001', 3, r.s, r.e);
      RAISE EXCEPTION 'FAIL: trainer_schedules に % - % を入れられた（期待: 拒否）', r.s, r.e;
    EXCEPTION WHEN check_violation THEN
      GET STACKED DIAGNOSTICS v_con = CONSTRAINT_NAME;
      IF v_con IS DISTINCT FROM 'trainer_schedules_start_before_end' THEN
        RAISE EXCEPTION 'FAIL: % - % が想定と違う制約 % で拒否された', r.s, r.e, v_con;
      END IF;
    END;
  END LOOP;

  -- 既存の行の UPDATE でも効く
  BEGIN
    UPDATE public.trainer_schedules SET end_time = '08:00'
     WHERE trainer_id = '14800000-1218-4000-8000-000000000001' AND day_of_week = 1
       AND start_time = '09:00';
    RAISE EXCEPTION 'FAIL: trainer_schedules を start >= end に UPDATE できた';
  EXCEPTION WHEN check_violation THEN
    GET STACKED DIAGNOSTICS v_con = CONSTRAINT_NAME;
    IF v_con IS DISTINCT FROM 'trainer_schedules_start_before_end' THEN
      RAISE EXCEPTION 'FAIL: UPDATE が想定と違う制約 % で拒否された', v_con;
    END IF;
  END;
  RAISE NOTICE 'OK: start >= end は INSERT / UPDATE とも trainer_schedules_start_before_end で拒否';
END $$;

-- (d) 例外の終日・時間帯
\echo '--- case d: T1 が例外（終日・時間帯）を入れられること'

DO $$
DECLARE cnt int;
BEGIN
  INSERT INTO public.trainer_schedule_exceptions (trainer_id, exception_date) VALUES
    ('14800000-1218-4000-8000-000000000001', DATE '2027-01-10');
  INSERT INTO public.trainer_schedule_exceptions (trainer_id, exception_date, start_time, end_time, kind) VALUES
    ('14800000-1218-4000-8000-000000000001', DATE '2027-01-11', '10:00', '24:00', 'off');

  SELECT count(*) INTO cnt FROM public.trainer_schedule_exceptions
   WHERE trainer_id = '14800000-1218-4000-8000-000000000001'
     AND exception_date IN (DATE '2027-01-10', DATE '2027-01-11')
     AND kind = 'off';
  IF cnt <> 2 THEN
    RAISE EXCEPTION 'FAIL: T1 の例外（終日・時間帯）が % 行（期待 2 行）', cnt;
  END IF;
  RAISE NOTICE 'OK: 例外の終日（NULL / NULL、kind の既定値 off）と時間帯（10:00-24:00）を入れられる';
END $$;

-- (e) 片方だけ NULL・start >= end の拒否
\echo '--- case e: 例外の片方だけ NULL・start >= end が拒否されること'

DO $$
DECLARE
  r     record;
  v_con text;
BEGIN
  FOR r IN SELECT * FROM (VALUES
      ('10:00'::time, NULL::time),
      (NULL::time,    '10:00'::time),
      ('10:00'::time, '10:00'::time),
      ('18:00'::time, '09:00'::time)
    ) AS t(s, e)
  LOOP
    BEGIN
      INSERT INTO public.trainer_schedule_exceptions (trainer_id, exception_date, start_time, end_time) VALUES
        ('14800000-1218-4000-8000-000000000001', DATE '2027-01-12', r.s, r.e);
      RAISE EXCEPTION 'FAIL: 例外に % - % を入れられた（期待: 拒否）', r.s, r.e;
    EXCEPTION WHEN check_violation THEN
      GET STACKED DIAGNOSTICS v_con = CONSTRAINT_NAME;
      IF v_con IS DISTINCT FROM 'trainer_schedule_exceptions_time_range_check' THEN
        RAISE EXCEPTION 'FAIL: 例外の % - % が想定と違う制約 % で拒否された', r.s, r.e, v_con;
      END IF;
    END;
  END LOOP;
  RAISE NOTICE 'OK: 片方だけ NULL・start >= end は trainer_schedule_exceptions_time_range_check で拒否';
END $$;

-- (f) kind が off 以外の拒否
\echo '--- case f: 例外の kind が未知の値だと拒否されること'

DO $$
DECLARE v_con text;
BEGIN
  BEGIN
    INSERT INTO public.trainer_schedule_exceptions (trainer_id, exception_date, start_time, end_time, kind) VALUES
      ('14800000-1218-4000-8000-000000000001', DATE '2027-01-13', '10:00', '12:00', 'busy');
    RAISE EXCEPTION 'FAIL: kind = busy の例外を入れられた（期待: 拒否）';
  EXCEPTION WHEN check_violation THEN
    GET STACKED DIAGNOSTICS v_con = CONSTRAINT_NAME;
    IF v_con IS DISTINCT FROM 'trainer_schedule_exceptions_kind_check' THEN
      RAISE EXCEPTION 'FAIL: kind = busy が想定と違う制約 % で拒否された', v_con;
    END IF;
  END;
  RAISE NOTICE 'OK: 未知の kind は trainer_schedule_exceptions_kind_check で拒否';
END $$;

-- (g) T1 の自分の例外の CRUD
\echo '--- case g: T1 が自分の例外を読める・更新できる・削除できること'

DO $$
DECLARE
  cnt   int;
  v_ts  timestamptz;
BEGIN
  -- 読める: 32（postgres が入れた）+ (d) の 2 行
  SELECT count(*) INTO cnt FROM public.trainer_schedule_exceptions
   WHERE trainer_id IN ('14800000-1218-4000-8000-000000000001', '14800000-1218-4000-8000-000000000002');
  IF cnt <> 3 THEN
    RAISE EXCEPTION 'FAIL: T1 に見える試験用の例外が % 行（期待 3 行 = 自分の行だけ）', cnt;
  END IF;

  -- 更新できる（updated_at がトリガーで now() になる）
  UPDATE public.trainer_schedule_exceptions
     SET start_time = '13:00', end_time = '17:00'
   WHERE id = '14800000-1218-4000-8000-000000000032';
  GET DIAGNOSTICS cnt = ROW_COUNT;
  IF cnt <> 1 THEN
    RAISE EXCEPTION 'FAIL: T1 の自分の例外の UPDATE が % 行（期待 1 行）', cnt;
  END IF;
  SELECT updated_at INTO v_ts FROM public.trainer_schedule_exceptions
   WHERE id = '14800000-1218-4000-8000-000000000032';
  IF v_ts IS DISTINCT FROM now() THEN
    RAISE EXCEPTION 'FAIL: UPDATE 後の updated_at が %（期待 now() = %）', v_ts, now();
  END IF;

  -- trainer_id を T2 に付け替えることはできない（WITH CHECK）
  BEGIN
    UPDATE public.trainer_schedule_exceptions
       SET trainer_id = '14800000-1218-4000-8000-000000000002'
     WHERE id = '14800000-1218-4000-8000-000000000032';
    RAISE EXCEPTION 'FAIL: T1 が自分の例外の trainer_id を T2 に付け替えられた';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;

  -- 削除できる
  DELETE FROM public.trainer_schedule_exceptions
   WHERE trainer_id = '14800000-1218-4000-8000-000000000001'
     AND exception_date = DATE '2027-01-10';
  GET DIAGNOSTICS cnt = ROW_COUNT;
  IF cnt <> 1 THEN
    RAISE EXCEPTION 'FAIL: T1 の自分の例外の DELETE が % 行（期待 1 行）', cnt;
  END IF;
  RAISE NOTICE 'OK: T1 は自分の例外を読める・更新できる（updated_at 更新）・削除できる。付け替えは拒否';
END $$;

-- (h) T1 は T2 の例外に触れない
\echo '--- case h: T1 が T2 の例外を見られない・書けないこと'

DO $$
DECLARE cnt int;
BEGIN
  SELECT count(*) INTO cnt FROM public.trainer_schedule_exceptions
   WHERE trainer_id = '14800000-1218-4000-8000-000000000002';
  IF cnt <> 0 THEN
    RAISE EXCEPTION 'FAIL: T1 に T2 の例外が % 行見える（期待 0 行）', cnt;
  END IF;

  BEGIN
    INSERT INTO public.trainer_schedule_exceptions (trainer_id, exception_date) VALUES
      ('14800000-1218-4000-8000-000000000002', DATE '2027-01-20');
    RAISE EXCEPTION 'FAIL: T1 が T2 の例外を INSERT できた';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;

  UPDATE public.trainer_schedule_exceptions SET start_time = '10:00', end_time = '11:00'
   WHERE id = '14800000-1218-4000-8000-000000000031';
  GET DIAGNOSTICS cnt = ROW_COUNT;
  IF cnt <> 0 THEN
    RAISE EXCEPTION 'FAIL: T1 が T2 の例外を % 行 UPDATE できた（期待 0 行）', cnt;
  END IF;

  DELETE FROM public.trainer_schedule_exceptions
   WHERE id = '14800000-1218-4000-8000-000000000031';
  GET DIAGNOSTICS cnt = ROW_COUNT;
  IF cnt <> 0 THEN
    RAISE EXCEPTION 'FAIL: T1 が T2 の例外を % 行 DELETE できた（期待 0 行）', cnt;
  END IF;
  RAISE NOTICE 'OK: T1 は T2 の例外を見られず、INSERT は拒否、UPDATE / DELETE は 0 行';
END $$;

-- -----------------------------------------------------------------------------
-- (i) 顧客 C1
-- -----------------------------------------------------------------------------
\echo '--- case i: 顧客 C1 が T1 の例外・稼働時間だけ見え、例外を書けないこと'

SET LOCAL request.jwt.claims = '{"sub":"14800000-1218-4000-8000-000000000011","role":"authenticated"}';
SET LOCAL request.jwt.claim.sub = '14800000-1218-4000-8000-000000000011';

DO $$
DECLARE cnt int;
BEGIN
  -- T1 の例外: 32（更新済み）と 2027-01-11 の 2 行
  SELECT count(*) INTO cnt FROM public.trainer_schedule_exceptions
   WHERE trainer_id = '14800000-1218-4000-8000-000000000001';
  IF cnt <> 2 THEN
    RAISE EXCEPTION 'FAIL: C1 に見える T1 の例外が % 行（期待 2 行）', cnt;
  END IF;
  SELECT count(*) INTO cnt FROM public.trainer_schedule_exceptions
   WHERE trainer_id = '14800000-1218-4000-8000-000000000002';
  IF cnt <> 0 THEN
    RAISE EXCEPTION 'FAIL: C1 に T2 の例外が % 行見える（期待 0 行）', cnt;
  END IF;

  SELECT count(*) INTO cnt FROM public.trainer_schedules
   WHERE trainer_id = '14800000-1218-4000-8000-000000000001';
  IF cnt <> 2 THEN
    RAISE EXCEPTION 'FAIL: C1 に見える T1 の稼働時間が % 行（期待 2 行）', cnt;
  END IF;
  SELECT count(*) INTO cnt FROM public.trainer_schedules
   WHERE trainer_id = '14800000-1218-4000-8000-000000000002';
  IF cnt <> 0 THEN
    RAISE EXCEPTION 'FAIL: C1 に T2 の稼働時間が % 行見える（期待 0 行）', cnt;
  END IF;

  BEGIN
    INSERT INTO public.trainer_schedule_exceptions (trainer_id, exception_date) VALUES
      ('14800000-1218-4000-8000-000000000001', DATE '2027-01-21');
    RAISE EXCEPTION 'FAIL: C1 が T1 の例外を INSERT できた';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;

  UPDATE public.trainer_schedule_exceptions SET start_time = '10:00', end_time = '11:00'
   WHERE trainer_id = '14800000-1218-4000-8000-000000000001';
  GET DIAGNOSTICS cnt = ROW_COUNT;
  IF cnt <> 0 THEN
    RAISE EXCEPTION 'FAIL: C1 が T1 の例外を % 行 UPDATE できた（期待 0 行）', cnt;
  END IF;

  DELETE FROM public.trainer_schedule_exceptions
   WHERE trainer_id = '14800000-1218-4000-8000-000000000001';
  GET DIAGNOSTICS cnt = ROW_COUNT;
  IF cnt <> 0 THEN
    RAISE EXCEPTION 'FAIL: C1 が T1 の例外を % 行 DELETE できた（期待 0 行）', cnt;
  END IF;
  RAISE NOTICE 'OK: C1 は T1 の例外・稼働時間だけ見え、例外は書けない';
END $$;

-- (j) 顧客 C2
\echo '--- case j: 顧客 C2 が T2 のものだけ見えること'

SET LOCAL request.jwt.claims = '{"sub":"14800000-1218-4000-8000-000000000012","role":"authenticated"}';
SET LOCAL request.jwt.claim.sub = '14800000-1218-4000-8000-000000000012';

DO $$
DECLARE cnt int;
BEGIN
  SELECT count(*) INTO cnt FROM public.trainer_schedule_exceptions
   WHERE trainer_id = '14800000-1218-4000-8000-000000000002';
  IF cnt <> 1 THEN
    RAISE EXCEPTION 'FAIL: C2 に見える T2 の例外が % 行（期待 1 行）', cnt;
  END IF;
  SELECT count(*) INTO cnt FROM public.trainer_schedule_exceptions
   WHERE trainer_id = '14800000-1218-4000-8000-000000000001';
  IF cnt <> 0 THEN
    RAISE EXCEPTION 'FAIL: C2 に T1 の例外が % 行見える（期待 0 行）', cnt;
  END IF;
  SELECT count(*) INTO cnt FROM public.trainer_schedules
   WHERE trainer_id = '14800000-1218-4000-8000-000000000001';
  IF cnt <> 0 THEN
    RAISE EXCEPTION 'FAIL: C2 に T1 の稼働時間が % 行見える（期待 0 行）', cnt;
  END IF;
  SELECT count(*) INTO cnt FROM public.trainer_schedules
   WHERE trainer_id = '14800000-1218-4000-8000-000000000002';
  IF cnt <> 1 THEN
    RAISE EXCEPTION 'FAIL: C2 に見える T2 の稼働時間が % 行（期待 1 行）', cnt;
  END IF;
  RAISE NOTICE 'OK: C2 は T2 の例外・稼働時間だけ見える';
END $$;

-- -----------------------------------------------------------------------------
-- (k) anon（JWT のクレーム無し）
-- -----------------------------------------------------------------------------
\echo '--- case k: anon は例外の表に権限エラーになること'

RESET ROLE;
SET LOCAL ROLE anon;
SET LOCAL request.jwt.claims = '';
SET LOCAL request.jwt.claim.sub = '';

DO $$
DECLARE cnt int;
BEGIN
  BEGIN
    SELECT count(*) INTO cnt FROM public.trainer_schedule_exceptions;
    RAISE EXCEPTION 'FAIL: anon が trainer_schedule_exceptions を SELECT できた（% 行）', cnt;
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  BEGIN
    INSERT INTO public.trainer_schedule_exceptions (trainer_id, exception_date) VALUES
      ('14800000-1218-4000-8000-000000000001', DATE '2027-01-22');
    RAISE EXCEPTION 'FAIL: anon が trainer_schedule_exceptions に INSERT できた';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  RAISE NOTICE 'OK: anon は trainer_schedule_exceptions の SELECT / INSERT が権限エラー';
END $$;

RESET ROLE;

ROLLBACK;

\echo ''
\echo 'ALL TRAINER SCHEDULES MULTI INTERVAL TESTS PASSED'
