-- =============================================================================
-- Migration: create_trainer_schedule_exceptions
-- 予約スケジュールグリッド（#148 フェーズA）その2: 日付単位の例外（休み）を持つ
-- trainer_schedule_exceptions を新設する
--
-- テスト: supabase/tests/trainer_schedules_multi_interval_test.sql。
--   rls_baseline_test.sql の「2. データの用意」にもこの表の行を足した
--
-- 方針:
--   1. 1行 = 1日の1件の例外。kind は今は 'off'（休み）だけ
--      - start_time / end_time が両方 NULL: 終日休み
--      - 両方あり（start_time < end_time）: その時間帯だけ休み
--      - 片方だけ NULL は不可（trainer_schedule_exceptions_time_range_check）
--   2. kind を増やすとき（例: 通常と違う時間で稼働する 'custom'）は、
--      trainer_schedule_exceptions_kind_check を DROP CONSTRAINT → ADD CONSTRAINT で作り直す
--   3. RLS のポリシーは trainer_schedules と同じ意味:
--      - トレーナーは自分の行を SELECT / INSERT / UPDATE / DELETE できる（trainer_id = 本人）
--      - 顧客は担当トレーナーの行を SELECT できる（予約の空き枠の表示に使う）
--      auth.uid() は (SELECT auth.uid()) で包み、行ごとではなく1回だけ評価させる
--   4. 権限: ALTER DEFAULT PRIVILEGES（20251230131753）で anon / authenticated に GRANT ALL が
--      自動で付くため、いったん剥がし、authenticated に SELECT / INSERT / UPDATE / DELETE だけを戻す。
--      anon は何もできない。service_role（Web の API Route）には明示的に付与する
--   5. CRUD の API・RPC はまだ作らない（Web / Mobile の作業で足す）
--   6. updated_at は共有のトリガー関数 public.update_updated_at_column() を使う
--      （20260923000000 で search_path '' / EXECUTE はオーナーのみ に固めた関数。
--        トリガー関数は発火時に EXECUTE 権限を必要としない）
--
-- 影響範囲:
--   - 既存の表・関数・ポリシーには触れない（新しい表を足すだけ）
--   - trainers を DELETE すると、この表の行も CASCADE で消える
--
-- 冪等性: CREATE ... IF NOT EXISTS と DO ブロックの存在確認で書いており、何度実行しても
--   同じ状態に収束する（REVOKE / GRANT / COMMENT は再実行しても結果が変わらない）
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. 表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.trainer_schedule_exceptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trainer_id uuid NOT NULL REFERENCES public.trainers(id) ON DELETE CASCADE,
  exception_date date NOT NULL,
  start_time time,
  end_time time,
  kind text NOT NULL DEFAULT 'off',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  -- 種類を増やすときは DROP CONSTRAINT → ADD CONSTRAINT で作り直す
  CONSTRAINT trainer_schedule_exceptions_kind_check
    CHECK (kind IN ('off')),
  -- 両方 NULL = 終日。両方ありなら start < end（end の 24:00:00 は可）
  CONSTRAINT trainer_schedule_exceptions_time_range_check
    CHECK (
      (start_time IS NULL AND end_time IS NULL)
      OR (start_time IS NOT NULL AND end_time IS NOT NULL AND start_time < end_time)
    )
);

CREATE INDEX IF NOT EXISTS idx_trainer_schedule_exceptions_trainer_date
  ON public.trainer_schedule_exceptions (trainer_id, exception_date);

-- -----------------------------------------------------------------------------
-- 2. updated_at トリガー（共有の関数を使う。新しい関数は作らない）
-- -----------------------------------------------------------------------------
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
     WHERE tgname = 'set_updated_at_trainer_schedule_exceptions'
       AND tgrelid = 'public.trainer_schedule_exceptions'::regclass
  ) THEN
    CREATE TRIGGER set_updated_at_trainer_schedule_exceptions
      BEFORE UPDATE ON public.trainer_schedule_exceptions
      FOR EACH ROW
      EXECUTE FUNCTION public.update_updated_at_column();
  END IF;
END $$;

-- -----------------------------------------------------------------------------
-- 3. RLS
-- -----------------------------------------------------------------------------
ALTER TABLE public.trainer_schedule_exceptions ENABLE ROW LEVEL SECURITY;

-- 顧客: 担当トレーナーの例外を読める
DROP POLICY IF EXISTS "trainer_schedule_exceptions_client_select" ON public.trainer_schedule_exceptions;
CREATE POLICY "trainer_schedule_exceptions_client_select"
  ON public.trainer_schedule_exceptions
  FOR SELECT
  TO authenticated
  USING (
    trainer_schedule_exceptions.trainer_id IN (
      SELECT c.trainer_id
        FROM public.clients c
       WHERE c.client_id = (SELECT auth.uid())
    )
  );

-- トレーナー: 自分の例外を読める
DROP POLICY IF EXISTS "trainer_schedule_exceptions_trainer_select" ON public.trainer_schedule_exceptions;
CREATE POLICY "trainer_schedule_exceptions_trainer_select"
  ON public.trainer_schedule_exceptions
  FOR SELECT
  TO authenticated
  USING (trainer_id = (SELECT auth.uid()));

-- トレーナー: 自分の例外を作れる
DROP POLICY IF EXISTS "trainer_schedule_exceptions_trainer_insert" ON public.trainer_schedule_exceptions;
CREATE POLICY "trainer_schedule_exceptions_trainer_insert"
  ON public.trainer_schedule_exceptions
  FOR INSERT
  TO authenticated
  WITH CHECK (trainer_id = (SELECT auth.uid()));

-- トレーナー: 自分の例外を更新できる（他人の trainer_id へ付け替えることはできない）
DROP POLICY IF EXISTS "trainer_schedule_exceptions_trainer_update" ON public.trainer_schedule_exceptions;
CREATE POLICY "trainer_schedule_exceptions_trainer_update"
  ON public.trainer_schedule_exceptions
  FOR UPDATE
  TO authenticated
  USING (trainer_id = (SELECT auth.uid()))
  WITH CHECK (trainer_id = (SELECT auth.uid()));

-- トレーナー: 自分の例外を削除できる
DROP POLICY IF EXISTS "trainer_schedule_exceptions_trainer_delete" ON public.trainer_schedule_exceptions;
CREATE POLICY "trainer_schedule_exceptions_trainer_delete"
  ON public.trainer_schedule_exceptions
  FOR DELETE
  TO authenticated
  USING (trainer_id = (SELECT auth.uid()));

-- -----------------------------------------------------------------------------
-- 4. 権限（ALTER DEFAULT PRIVILEGES 対策）
-- -----------------------------------------------------------------------------
REVOKE ALL ON public.trainer_schedule_exceptions FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.trainer_schedule_exceptions TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.trainer_schedule_exceptions TO service_role;

-- -----------------------------------------------------------------------------
-- 5. COMMENT
-- -----------------------------------------------------------------------------
COMMENT ON TABLE public.trainer_schedule_exceptions IS
  'トレーナーの日付単位の稼働の例外。trainer_schedules（週ごとの区間）より優先する。'
  '今は kind = ''off''（休み）だけ。start_time / end_time が両方 NULL なら終日、'
  '両方ありならその時間帯だけ休み。RLS: トレーナーは自分の行を CRUD、顧客は担当トレーナーの行を SELECT';
COMMENT ON COLUMN public.trainer_schedule_exceptions.exception_date IS
  '例外の日付（トレーナーの現地の暦日。JST）';
COMMENT ON COLUMN public.trainer_schedule_exceptions.start_time IS
  '休みの開始（含む）。NULL なら終日（end_time も NULL）';
COMMENT ON COLUMN public.trainer_schedule_exceptions.end_time IS
  '休みの終了（含まない）。日の終わりは 24:00:00。NULL なら終日（start_time も NULL）';
COMMENT ON COLUMN public.trainer_schedule_exceptions.kind IS
  '例外の種類。今は ''off'' だけ。増やすときは trainer_schedule_exceptions_kind_check を作り直す'
  '（例: 通常と違う時間で稼働する ''custom''）';

-- -----------------------------------------------------------------------------
-- 6. 確かめる（違えば例外で止め、この migration ごと戻す。別の付与者の GRANT が残る場合に備える）
-- -----------------------------------------------------------------------------
DO $$
DECLARE
  v_bad text;
BEGIN
  SELECT string_agg(u.priv, ', ' ORDER BY u.ord)
    INTO v_bad
    FROM unnest(ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER'])
         WITH ORDINALITY AS u(priv, ord)
   WHERE has_table_privilege('anon', 'public.trainer_schedule_exceptions', u.priv);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'trainer_schedule_exceptions の anon に権限が残っている: %。'
                    '別の付与者や PUBLIC への GRANT が残っていないか確かめる', v_bad;
  END IF;

  SELECT string_agg(u.priv, ', ' ORDER BY u.ord)
    INTO v_bad
    FROM unnest(ARRAY['TRUNCATE', 'REFERENCES', 'TRIGGER'])
         WITH ORDINALITY AS u(priv, ord)
   WHERE has_table_privilege('authenticated', 'public.trainer_schedule_exceptions', u.priv);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'trainer_schedule_exceptions の authenticated に余計な権限が残っている: %', v_bad;
  END IF;
END $$;
