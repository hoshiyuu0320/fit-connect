-- =============================================================================
-- Migration: trainer_schedules_multi_interval
-- 予約スケジュールグリッド（#148 フェーズA）その1: trainer_schedules に、同じ曜日の
-- 時間帯を複数持てるようにする（例: 月曜 09:00-12:00 と 15:00-20:00）
--
-- テスト: supabase/tests/trainer_schedules_multi_interval_test.sql
--
-- 変更:
--   1. UNIQUE (trainer_id, day_of_week) を外す（20260216221905 の表定義の無名の制約。
--      名前は自動で付くので、列の組で pg_constraint から探して外す）
--   2. CHECK (start_time < end_time) を trainer_schedules_start_before_end として足す。
--      NOT VALID で足し、既存の行に違反が無いときだけ VALIDATE する（違反があれば NOTICE を
--      出して NOT VALID のまま残す。新しい INSERT / UPDATE には、どちらでも効く）。
--      既存の is_available = false の行は、画面の都合で start >= end のまま保存されている
--      かもしれないため、行を書き換えずに通す
--      end_time '24:00:00' は time で表せ、'23:59:59' より大きいので、グリッドの終端 24:00 は通る
--   3. 外した一意索引の代わりに、(trainer_id, day_of_week, start_time) の索引を足す
--
-- 影響範囲:
--   - RLS・ポリシー・トリガーには触れない
--   - Web の upsertTrainerSchedules（upsert の onConflict: 'trainer_id,day_of_week'）は、
--     一意制約が無くなると 42P10 で失敗する。複数区間の保存（削除して入れ直す等）へ
--     書き換えが要る（#148 の Web 側の作業）
--   - 時間帯の重なり（同じ曜日の 09:00-12:00 と 11:00-13:00）は DB では止めない
--     （保存する側で正規化する）
--
-- 冪等性: DROP CONSTRAINT は列の組で探して有るときだけ、CHECK は名前で有無を見てから足す。
--   索引は IF NOT EXISTS。COMMENT は再実行しても結果が変わらない
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. UNIQUE (trainer_id, day_of_week) を外す
-- -----------------------------------------------------------------------------
DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT con.conname
      FROM pg_constraint con
     WHERE con.conrelid = 'public.trainer_schedules'::regclass
       AND con.contype = 'u'
       AND (SELECT array_agg(a.attname::text ORDER BY a.attname)
              FROM unnest(con.conkey) AS k(attnum)
              JOIN pg_attribute a
                ON a.attrelid = con.conrelid AND a.attnum = k.attnum)
           = ARRAY['day_of_week', 'trainer_id']
  LOOP
    EXECUTE format('ALTER TABLE public.trainer_schedules DROP CONSTRAINT %I', r.conname);
    RAISE NOTICE 'trainer_schedules: 一意制約 % を外した', r.conname;
  END LOOP;
END $$;

-- 名前で残っている場合の保険（上で外れていれば何もしない）
ALTER TABLE public.trainer_schedules
  DROP CONSTRAINT IF EXISTS trainer_schedules_trainer_id_day_of_week_key;

-- -----------------------------------------------------------------------------
-- 2. CHECK (start_time < end_time)
-- -----------------------------------------------------------------------------
DO $$
DECLARE
  v_bad bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.trainer_schedules'::regclass
       AND conname = 'trainer_schedules_start_before_end'
  ) THEN
    ALTER TABLE public.trainer_schedules
      ADD CONSTRAINT trainer_schedules_start_before_end
      CHECK (start_time < end_time) NOT VALID;
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.trainer_schedules'::regclass
       AND conname = 'trainer_schedules_start_before_end'
       AND NOT convalidated
  ) THEN
    SELECT count(*) INTO v_bad
      FROM public.trainer_schedules
     WHERE NOT (start_time < end_time);

    IF v_bad = 0 THEN
      ALTER TABLE public.trainer_schedules
        VALIDATE CONSTRAINT trainer_schedules_start_before_end;
    ELSE
      RAISE NOTICE 'trainer_schedules: start_time >= end_time の既存の行が % 行あるため、'
                   'trainer_schedules_start_before_end は NOT VALID のまま残す'
                   '（新しい INSERT / UPDATE には効く。行を直したあと VALIDATE CONSTRAINT で検証する）', v_bad;
    END IF;
  END IF;
END $$;

-- -----------------------------------------------------------------------------
-- 3. 索引（外した一意索引の代わり。トレーナー × 曜日で開始時刻の順に引く）
-- -----------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_trainer_schedules_trainer_dow_start
  ON public.trainer_schedules (trainer_id, day_of_week, start_time);

-- -----------------------------------------------------------------------------
-- 4. COMMENT
-- -----------------------------------------------------------------------------
COMMENT ON TABLE public.trainer_schedules IS
  'トレーナーの週ごとの稼働時間帯。1行 = 1曜日の1区間で、同じ曜日に複数の区間を持てる'
  '（20261218000000 で UNIQUE (trainer_id, day_of_week) を外した）。'
  '区間の重なりは DB では止めない。日付単位の休みは trainer_schedule_exceptions';
COMMENT ON COLUMN public.trainer_schedules.start_time IS
  '区間の開始（含む）。start_time < end_time（trainer_schedules_start_before_end）';
COMMENT ON COLUMN public.trainer_schedules.end_time IS
  '区間の終了（含まない）。日の終わりは 24:00:00';
COMMENT ON COLUMN public.trainer_schedules.is_available IS
  '稼働する区間か。複数区間の運用では稼働する区間だけを行として持つ想定。'
  'false は単一区間時代の「その曜日は休み」の名残';
COMMENT ON CONSTRAINT trainer_schedules_start_before_end ON public.trainer_schedules IS
  'start_time < end_time。既存の行に違反があれば NOT VALID のまま（20261218000000 の NOTICE 参照）';
