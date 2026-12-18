-- =============================================================================
-- Migration: trainer_schedule_exceptions_custom
-- 予約スケジュールグリッド（#148）その3: trainer_schedule_exceptions に kind = 'custom'
-- （その日だけ、通常と違う時間帯で稼働する）を足す
--
-- テスト: supabase/tests/trainer_schedule_exceptions_custom_test.sql。
--   trainer_schedules_multi_interval_test.sql の (f)（'custom' が拒否されること）は、
--   この migration で 'custom' が通るようになるため、未知の kind（'busy'）で確かめる形に直した
--
-- 変更:
--   1. trainer_schedule_exceptions_kind_check を DROP → ADD で作り直し、kind IN ('off', 'custom') にする
--      （20261218000100 の方針 2 のとおり）
--   2. CHECK trainer_schedule_exceptions_custom_has_times を足す:
--      kind = 'custom' の行は start_time / end_time が両方ある（終日の custom は不可）。
--      「その日は終日稼働」は 00:00-24:00 の custom で表す
--      既存の行は 'off' だけ（kind_check で 'custom' は入れられなかった）なので違反は無く、そのまま検証して足す
--   3. COMMENT（表・kind・start_time・end_time）を custom に合わせて書き直す
--
-- 意味（日付 D の実際の稼働 = 曜日の区間（trainer_schedules）から off を引き、custom を足したもの）:
--   - off（両方 NULL）      : D は終日休み（custom も含め、基本の区間をすべて消す）
--   - off（時間帯あり）     : その時間帯だけ休み
--   - custom（時間帯あり）  : その時間帯を稼働に足す（基本の区間に無くてもよい）
--   off と custom の時間帯の重なりは DB では止めない（保存する側 = Web の API で正規化する）
--
-- 影響範囲:
--   - RLS のポリシーは kind を見ない（trainer_id だけで判定する）ので変えない。
--     トレーナーは自分の custom の行も CRUD でき、顧客は担当トレーナーの custom の行を SELECT できる
--   - 権限（GRANT）も変えない
--   - trainer_schedule_exceptions_time_range_check（両方 NULL か、両方あって start < end）はそのまま
--   - Mobile の model は kind を文字列で受ける。custom を解釈するのはフェーズ B（顧客の予約画面）
--
-- 冪等性: kind_check は DROP CONSTRAINT IF EXISTS → ADD。custom_has_times は名前で有無を見てから足す。
--   COMMENT は再実行しても結果が変わらない
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. kind_check を作り直す（'off' / 'custom'）
-- -----------------------------------------------------------------------------
ALTER TABLE public.trainer_schedule_exceptions
  DROP CONSTRAINT IF EXISTS trainer_schedule_exceptions_kind_check;
ALTER TABLE public.trainer_schedule_exceptions
  ADD CONSTRAINT trainer_schedule_exceptions_kind_check
  CHECK (kind IN ('off', 'custom'));

-- -----------------------------------------------------------------------------
-- 2. custom は時間帯が要る（終日の custom は不可）
-- -----------------------------------------------------------------------------
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.trainer_schedule_exceptions'::regclass
       AND conname = 'trainer_schedule_exceptions_custom_has_times'
  ) THEN
    ALTER TABLE public.trainer_schedule_exceptions
      ADD CONSTRAINT trainer_schedule_exceptions_custom_has_times
      CHECK (kind <> 'custom' OR (start_time IS NOT NULL AND end_time IS NOT NULL));
  END IF;
END $$;

-- -----------------------------------------------------------------------------
-- 3. COMMENT
-- -----------------------------------------------------------------------------
COMMENT ON TABLE public.trainer_schedule_exceptions IS
  'トレーナーの日付単位の稼働の例外。trainer_schedules（週ごとの区間）より優先する。'
  'その日の稼働 = 曜日の区間 − off ＋ custom。'
  'kind = ''off''（休み）: start_time / end_time が両方 NULL なら終日、両方ありならその時間帯だけ休み。'
  'kind = ''custom''（その日だけの稼働）: 時間帯が必須（20261218000200）。'
  'RLS: トレーナーは自分の行を CRUD、顧客は担当トレーナーの行を SELECT（kind によらない）';
COMMENT ON COLUMN public.trainer_schedule_exceptions.start_time IS
  '例外の開始（含む）。NULL なら終日（end_time も NULL。kind = ''off'' のときだけ）';
COMMENT ON COLUMN public.trainer_schedule_exceptions.end_time IS
  '例外の終了（含まない）。日の終わりは 24:00:00。NULL なら終日（start_time も NULL。kind = ''off'' のときだけ）';
COMMENT ON COLUMN public.trainer_schedule_exceptions.kind IS
  '例外の種類。''off'' = 休み（終日または時間帯）、''custom'' = その日だけ稼働する時間帯（時間帯必須）。'
  '増やすときは trainer_schedule_exceptions_kind_check を作り直す';
COMMENT ON CONSTRAINT trainer_schedule_exceptions_kind_check ON public.trainer_schedule_exceptions IS
  'kind IN (''off'', ''custom'')（20261218000200 で custom を足した）';
COMMENT ON CONSTRAINT trainer_schedule_exceptions_custom_has_times ON public.trainer_schedule_exceptions IS
  'kind = ''custom'' は start_time / end_time が両方ある（終日の custom は不可。終日稼働は 00:00-24:00 で表す）';

-- -----------------------------------------------------------------------------
-- 4. 確かめる（違えば例外で止め、この migration ごと戻す）
-- -----------------------------------------------------------------------------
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
    RAISE EXCEPTION 'trainer_schedule_exceptions の CHECK 制約が無いか未検証: %', v_bad;
  END IF;

  IF pg_get_constraintdef(
       (SELECT con.oid FROM pg_constraint con
         WHERE con.conrelid = 'public.trainer_schedule_exceptions'::regclass
           AND con.conname = 'trainer_schedule_exceptions_kind_check'))
     NOT LIKE '%custom%' THEN
    RAISE EXCEPTION 'trainer_schedule_exceptions_kind_check が custom を許していない';
  END IF;
END $$;
