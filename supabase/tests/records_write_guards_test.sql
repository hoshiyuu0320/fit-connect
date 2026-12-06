-- =============================================================================
-- 記録の表（体重・食事・運動）の書き込みガード テスト
-- （20261205000000_records_write_guards.sql、フェーズ5.14）
--
-- 目的: weight_records / meal_records / exercise_records で、顧客（authenticated）が書ける行・列・値が
-- migration のヘッダーの決まりどおりであること（5.8・5.11 と同じく、顧客が書ける行・列・値を決める）と、
-- 正規の書き込み経路が壊れていないことを確かめる。
--   正規の書き込み経路: Mobile のヘルスケアの体重の取り込み（healthkit の INSERT / UPDATE）/
--   各 repository の create / update / delete（タスク 10.2 の直接記録。id をアプリが決める INSERT を含む）/
--   parse-message-tags・delete-account（service_role）/ FK の参照動作 / postgres
--
-- 実行方法（FIT-CONNECT リポジトリルートから。ローカル Supabase スタック起動中）:
--   bash supabase/tests/run_all.sh supabase/tests/records_write_guards_test.sql
--   または
--   docker exec -i supabase_db_fit-connect psql -U postgres -d postgres \
--     -v ON_ERROR_STOP=1 -f - < supabase/tests/records_write_guards_test.sql
--   ※ コンテナ名は環境に合わせて読み替える
--
-- - 全ケース成功時のみ最終行に「ALL RECORDS WRITE GUARDS TESTS PASSED」が出力される
-- - 期待と異なる挙動があれば RAISE EXCEPTION 'FAIL: ...' で即座に異常終了する
-- - 試験データは BEGIN...ROLLBACK 内で作成され、DB には一切残らない
--   （試験用の行は UUID が a14e1205-0000-4000-8000- で始まる。i1 の取り込みの 1 行だけは既定の id）
-- - マイグレーション未適用の DB では case b1 で FAIL する（TDD の RED 確認用）
-- - 前提 migration: 20261205000000（本ガード）
-- - messages への INSERT で call_parse_message_tags が動く。Vault が空なら外へ送らない（WARNING だけ出る）。
--   登録済みでも pg_net のキューは ROLLBACK で消える。COMMIT にしないこと
-- - now() はトランザクションの開始時刻で、ガードの中の now() と同じ値になる。recorded_at の範囲の境目
--   （now() − 31 日・上限の now() + 10 分・healthkit の体重の上限の now() + 1 日）は、ちょうどの値（通る）と
--   1 マイクロ秒外（拒否）で確かめる
--
-- 拒否の判定基準（「別の理由で落ちたのに PASS」「0 行 no-op なのに PASS」を防ぐ）:
--   - トリガーによる拒否: SQLSTATE = '42501' かつ SQLERRM = 固定コード の完全一致
--       ANON_WRITE_FORBIDDEN / RECORDS_SOURCE_FORBIDDEN / RECORDS_MESSAGE_ID_FORBIDDEN /
--       RECORDS_RECORDED_AT_OUT_OF_RANGE / RECORDS_UPDATE_FORBIDDEN / RECORDS_COLUMN_LOCKED /
--       RECORDS_DELETE_FORBIDDEN / RECORDS_GUARD_UNKNOWN_TABLE
--   - 表の権限（GRANT）による拒否: SQLSTATE = '42501' かつ SQLERRM =
--     'permission denied for table <期待する表名>' の完全一致
--   - RLS の WITH CHECK による拒否: SQLSTATE = '42501' かつ SQLERRM =
--     'new row violates row-level security policy for table "<期待する表名>"' の完全一致
--   - 例外が出ずに終わった場合は ROW_COUNT が 0 でも FAIL（UPDATE / DELETE の拒否ケースは、
--     事前に対象行がその呼び出し元から見えることを確かめてから実行する。case a1）
--   - 「0 行」が期待のケース（他人の行・RLS で行が除かれるもの）は、ROW_COUNT = 0 を確かめる
--   - 拒否のあとに行が変わっていないことは、postgres で取ったスナップショット
--     （試験用の全行の to_jsonb）との比較で確かめる（case f1 / h4）
--
-- 試験データ（a14e1205-0000-4000-8000-<下の 12 桁>）:
--   トレーナー T（00000000a001）
--   顧客 C（00000000c001。T の顧客。主な呼び出し元）/ D（00000000c002。T の別の顧客）/
--        E（00000000c003。T の顧客。j1 で削除）
--   メッセージ MC（00000000d001。C → T。2 日前）/ MC2（00000000d002。C → T。40 日前。i10 で記録を作り直す）
--   記録（W = 体重 / M = 食事 / X = 運動。recorded_at は 2 日前、created_at・updated_at は 2026-01-15 の固定値）:
--     W_m・M_m・X_m          C・manual（UPDATE の対象）
--     W_hk                   C・healthkit（ヘルスケアの取り込みの行）
--     W_msg・M_msg・X_msg    C・message・message_id = MC（parse-message-tags が作る行）
--     W_null・M_null・X_null C・source が NULL
--     W_old                  C・manual・recorded_at が 40 日前
--     W_del・M_del・X_del    C・manual（i9 で消す）
--     W_D・M_D・X_D          D・manual（他人の行）
--     W_E・M_E・X_E          E・manual（j1 の CASCADE で消える）
--     W_svc・M_svc・X_svc    C・message・message_id = MC2・recorded_at = MC2 の送信時刻（i10 で消して作り直す）
--   INSERT で使う id: W_ins・W_ins2・W_lo・W_hi・W_hk6h・W_hk2359・W_hk1d・W_hkeod・M_ins・M_ins2・X_ins・X_ins2
--     （通るもの）/ W_new・M_new・X_new（拒否されるもの）/ Z（id を変える UPDATE の値）
--
-- 直せる列（ガードの許可列。updated_at は比べずに now() にする）:
--   体重: weight, notes, recorded_at
--   食事: meal_type, notes, images, calories, protein_g, fat_g, carbs_g, estimated_by_ai, ai_foods, ai_source, recorded_at
--   運動: exercise_type, memo, images, duration, distance, calories, recorded_at
-- 直せない列（3 表とも）: id, client_id, source, message_id, created_at
--
-- 検証ケース:
--   A. 前提
--     a1  C から自分の行（W_m・W_hk・W_msg・W_null・W_old・W_del・W_svc / M_m・M_msg・M_null・M_del・M_svc /
--         X_m・X_msg・X_null・X_del・X_svc）が見え、D・E の行は見えない。T からは C の W_m が見える
--   B. 顧客 C の INSERT の拒否
--     b1  source: 3 表とも 'message'（message_id 付き = parse-message-tags の形）・NULL、食事・運動の
--         'healthkit'（recorded_at が既定・now() + 6 時間）、体重の CHECK に無い値 → 各 RECORDS_SOURCE_FORBIDDEN
--     b2  message_id: 3 表とも source = manual + message_id = MC（C 自身が送ったメッセージ）、
--         体重の healthkit + message_id → 各 RECORDS_MESSAGE_ID_FORBIDDEN
--     b3  recorded_at（上限は now() + 10 分。体重の healthkit だけ now() + 1 日）
--         → 各 RECORDS_RECORDED_AT_OUT_OF_RANGE:
--         3 表の manual の now() + 10 分 + 1 µs・now() + 1 日・now() − 31 日 − 1 µs・infinity・-infinity・NULL /
--         体重の manual の now() + 11 分・+ 6 時間・+ 23 時間 59 分 /
--         体重の healthkit の now() + 1 日 + 1 µs・+ 1 日 + 1 分・+ 2 日・now() − 31 日 − 1 µs・infinity・NULL
--     b4  他人の client_id: C が D の記録を INSERT（3 表）/ T が C の記録を INSERT（3 表）
--         → 各 RLS の WITH CHECK で拒否（ガードの後）
--   C. 顧客 C の UPDATE の拒否
--     c1  直せない列（id / client_id / source / message_id / created_at）を 3 表で 1 列ずつ
--         → 各 RECORDS_COLUMN_LOCKED
--     c2  直せる列と直せない列を同時に（3 表）/ W_hk の source を manual に → 各 RECORDS_COLUMN_LOCKED
--     c3  直せない行: *_msg（直せる列だけ / source = 'manual' と一緒に / message_id = NULL）・*_null
--         → 各 RECORDS_UPDATE_FORBIDDEN
--     c4  recorded_at を範囲の外へ（上限は行の source で決まる）→ 各 RECORDS_RECORDED_AT_OUT_OF_RANGE:
--         W_m（manual）の now() + 1 日・+ 23 時間 / W_hk（healthkit）の now() + 1 日 + 1 µs・+ 1 日 + 1 分・
--         now() − 32 日 / W_old の now() − 41 日 / M_m の infinity・NULL・+ 23 時間 /
--         X_m の now() + 10 分 + 1 µs・+ 23 時間。
--         W_m の source（直せない列）を healthkit にし、recorded_at を now() + 23 時間に → RECORDS_COLUMN_LOCKED
--     c5  upsert（PostgREST の Prefer: resolution=merge-duplicates の形 = INSERT ... ON CONFLICT (id) DO UPDATE）:
--         W_msg・M_msg へ → 各 RECORDS_UPDATE_FORBIDDEN / W_m の source を変える → RECORDS_COLUMN_LOCKED
--     c6  他人の行: C が W_D・M_D・X_D を UPDATE / T が W_m・M_m・X_m を UPDATE → 各 0 行
--   D. 顧客 C の DELETE の拒否
--     d1  *_msg・*_null・W_hk → 各 RECORDS_DELETE_FORBIDDEN
--     d2  他人の行: C が W_D・M_D・X_D を DELETE / T が W_del・M_del・X_del を DELETE → 各 0 行
--   E. anon
--     e1  anon（クレームなし）: 3 表の INSERT / UPDATE / DELETE → 各 permission denied
--     e2  anon + C のクレーム: 3 表の INSERT / UPDATE / DELETE → 各 permission denied
--     e3  anon（クレームなし）の SELECT → エラーなし・0 行（SELECT の GRANT は残す）
--   F. 拒否後の不変
--     f1  B〜E のあと、試験用の全行がスナップショットと同じ
--   H. トリガー層だけ（SAVEPOINT の中でだけ anon に 3 表の INSERT / UPDATE / DELETE を戻す。
--      将来 GRANT が戻っても閉じていることの確認）
--     h1  anon（クレームなし）の INSERT（3 表）→ 各 ANON_WRITE_FORBIDDEN（BEFORE トリガーは WITH CHECK より先）
--     h2  anon + C のクレーム: *_m の UPDATE / *_del の DELETE → 各 ANON_WRITE_FORBIDDEN
--     h3  anon（クレームなし）の UPDATE / DELETE → 各 0 行（RLS）
--     h4  H のあと行が変わっておらず、SAVEPOINT で戻すと権限が元に戻る
--     h5  （fail closed）3 表以外の表（public の別の表・別のスキーマの同じ名前の表）に付けると、顧客の
--         INSERT は RECORDS_GUARD_UNKNOWN_TABLE、postgres は素通し（SAVEPOINT で戻す）
--   I. 正規経路（回帰確認）
--     i1  ヘルスケアの取り込みの INSERT（{client_id, weight, notes: null, recorded_at: 29 日前, source: healthkit}・
--         id は既定・RETURNING）→ 1 行。範囲の境目 recorded_at = now() − 31 日（healthkit）・now() + 10 分（manual）
--         → 各 1 行。created_at / updated_at は now()。
--         healthkit の先の日時（その日の記録に日付の終わりの時刻を付けるアプリのサンプル）: now() + 6 時間・
--         + 23 時間 59 分・ちょうど now() + 1 日（上の境目）・今日の 23:59 JST → 各 1 行・recorded_at は送った値のまま
--     i2  ヘルスケアの取り込みの UPDATE（W_hk に {weight, recorded_at}。recorded_at を now() + 23 時間・
--         ちょうど now() + 1 日・3 日前に変える / 同じ値）→ 各 1 行・値
--     i3  10.2 の直接記録の INSERT（id をアプリが決める）: recorded_at を省略・過去の日時・source を省略、
--         created_at / updated_at に過去の値を送る → 各 1 行。created_at / updated_at は now()、
--         recorded_at は送った値（省略なら now()）
--     i4  同じ id でもう一度 INSERT（3 表）→ 各 23505（アプリの再送の判定に使う）
--     i5  直せる列をすべて UPDATE（3 表）→ 各 1 行・値。直せない列は不変・updated_at は now()
--     i6  updated_at を送る UPDATE（体重 = set_updated_at がガードより先 / 食事・運動 = ガードが先）→ 各 now()。
--         set_updated_at を止めても（SAVEPOINT で戻す）ガードだけで now() になる
--     i7  直せない列に今と同じ値を送る UPDATE（行の全列を送る PATCH の形。3 表）→ 各 1 行
--     i8  recorded_at が 31 日より前の行（W_old）の、recorded_at を変えない UPDATE → 各 1 行
--     i9  manual の行の DELETE（W_del・M_del・X_del・i3 の W_ins）→ 各 1 行
--     i10 service_role: parse-message-tags（メッセージの編集: message_id で 3 表を DELETE → INSERT。
--         recorded_at は 40 日前の送信時刻・source = message・message_id 付き・体重は RETURNING）→ 各 1 行・値
--     i11 postgres は素通し（message の行の直せない列の UPDATE・DELETE、created_at を送る INSERT はその値のまま）/
--         service_role も message の行を UPDATE / DELETE できる（SAVEPOINT で戻す）
--   J. FK の参照動作
--     j1  service_role が顧客 E を DELETE（delete-account）→ W_E・M_E・X_E が CASCADE で消える
--   G. カタログ確認（postgres）
--     g1  ガードトリガー 3 本が存在・有効・BEFORE ROW・INSERT / UPDATE / DELETE・列指定なし・records_guard_write() を呼ぶ
--     g2  ガード関数が SECURITY INVOKER・search_path=""・EXECUTE は PUBLIC / anon / authenticated /
--         service_role のどれにも無い（proacl が NULL でない）
--     g3  anon: 3 表の INSERT / UPDATE（列単位を含む）・DELETE が無く、SELECT は残っている
--     g4  authenticated・service_role: 3 表の SELECT / INSERT / UPDATE / DELETE が残っている
--     g5  3 表の列 = このテストの直せる列 ∪ 直せない列 ∪ {updated_at}（列が足されたら、顧客が直せるかを
--         決めて、ガードの許可列とこのテストの c1 / i5 に足す）
--     g6  authenticator（PostgREST の接続ロール）の所属ロールがちょうど {anon, authenticated, service_role}
-- =============================================================================

\set ON_ERROR_STOP on

BEGIN;

-- -----------------------------------------------------------------------------
-- 共通のヘルパー（pg_temp に作成。ROLLBACK と共に消える）
--   SECURITY INVOKER（既定）のため、呼び出し時の current_user のまま DML が実行される
-- -----------------------------------------------------------------------------
\echo '--- setup: ヘルパー作成'

-- 試験用の id（未知の名前は NULL）
CREATE FUNCTION pg_temp.rw_id(p_name text) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$
  SELECT ('a14e1205-0000-4000-8000-' || CASE p_name
    WHEN 'T'      THEN '00000000a001'
    WHEN 'C'      THEN '00000000c001'
    WHEN 'D'      THEN '00000000c002'
    WHEN 'E'      THEN '00000000c003'
    WHEN 'MC'     THEN '00000000d001'
    WHEN 'MC2'    THEN '00000000d002'
    WHEN 'W_m'    THEN '000000001001'
    WHEN 'W_hk'   THEN '000000001002'
    WHEN 'W_msg'  THEN '000000001003'
    WHEN 'W_null' THEN '000000001004'
    WHEN 'W_old'  THEN '000000001005'
    WHEN 'W_del'  THEN '000000001006'
    WHEN 'W_D'    THEN '000000001007'
    WHEN 'W_E'    THEN '000000001008'
    WHEN 'W_svc'  THEN '000000001009'
    WHEN 'W_ins'  THEN '0000000010a1'
    WHEN 'W_ins2' THEN '0000000010a2'
    WHEN 'W_lo'   THEN '0000000010a3'
    WHEN 'W_hi'   THEN '0000000010a4'
    WHEN 'W_hk6h'   THEN '0000000010b1'
    WHEN 'W_hk2359' THEN '0000000010b2'
    WHEN 'W_hk1d'   THEN '0000000010b3'
    WHEN 'W_hkeod'  THEN '0000000010b4'
    WHEN 'W_new'  THEN '0000000010ff'
    WHEN 'M_m'    THEN '000000002001'
    WHEN 'M_msg'  THEN '000000002003'
    WHEN 'M_null' THEN '000000002004'
    WHEN 'M_del'  THEN '000000002006'
    WHEN 'M_D'    THEN '000000002007'
    WHEN 'M_E'    THEN '000000002008'
    WHEN 'M_svc'  THEN '000000002009'
    WHEN 'M_ins'  THEN '0000000020a1'
    WHEN 'M_ins2' THEN '0000000020a2'
    WHEN 'M_new'  THEN '0000000020ff'
    WHEN 'X_m'    THEN '000000003001'
    WHEN 'X_msg'  THEN '000000003003'
    WHEN 'X_null' THEN '000000003004'
    WHEN 'X_del'  THEN '000000003006'
    WHEN 'X_D'    THEN '000000003007'
    WHEN 'X_E'    THEN '000000003008'
    WHEN 'X_svc'  THEN '000000003009'
    WHEN 'X_ins'  THEN '0000000030a1'
    WHEN 'X_ins2' THEN '0000000030a2'
    WHEN 'X_new'  THEN '0000000030ff'
    WHEN 'Z'      THEN '00000000ffff'
  END)::uuid
$$;

-- 表の名前 → 試験データの名前の頭文字（W / M / X）
CREATE FUNCTION pg_temp.rw_prefix(p_tbl text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $fn$
BEGIN
  CASE p_tbl
    WHEN 'weight_records'   THEN RETURN 'W';
    WHEN 'meal_records'     THEN RETURN 'M';
    WHEN 'exercise_records' THEN RETURN 'X';
    ELSE RAISE EXCEPTION 'テストの誤り: 未知の表 %', p_tbl;
  END CASE;
END
$fn$;

-- 表の名前 → メモの列（体重・食事は notes、運動は memo）
CREATE FUNCTION pg_temp.rw_note_col(p_tbl text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN p_tbl = 'exercise_records' THEN 'memo' ELSE 'notes' END
$$;

-- 呼び出し元を切り替える（SET LOCAL なので次の切り替えかトランザクションの終わりまで有効）
--   'postgres'     : RESET ROLE（クレームなし。RLS を通らない）
--   'service_role' : Edge Functions（{"role":"service_role"}）
--   'anon'         : クレームなしの anon（公開キーだけの要求）
--   'anon:<名前>'  : その人の JWT クレームを持った anon（GRANT 層だけを単独で確かめる）
--   それ以外       : その人（pg_temp.rw_id の名前）の authenticated
-- 切り替え後に current_user と auth.uid() が期待どおりかを確かめる（前提崩れの検出）
CREATE FUNCTION pg_temp.rw_as(p_who text) RETURNS void LANGUAGE plpgsql AS $fn$
DECLARE
  v_role   text;
  v_sub    uuid;
  v_claims text := '';
BEGIN
  RESET ROLE;
  IF p_who = 'postgres' THEN
    v_role := NULL;
  ELSIF p_who = 'service_role' THEN
    v_role := 'service_role';
    v_claims := '{"role":"service_role"}';
  ELSIF p_who = 'anon' THEN
    v_role := 'anon';
  ELSE
    v_role := CASE WHEN p_who LIKE 'anon:%' THEN 'anon' ELSE 'authenticated' END;
    v_sub := pg_temp.rw_id(CASE WHEN p_who LIKE 'anon:%' THEN substr(p_who, 6) ELSE p_who END);
    IF v_sub IS NULL THEN
      RAISE EXCEPTION 'テストの誤り: 未知の呼び出し元 %', p_who;
    END IF;
    v_claims := json_build_object('sub', v_sub, 'role', 'authenticated')::text;
  END IF;

  PERFORM set_config('request.jwt.claims', v_claims, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(v_sub::text, ''), true);
  IF v_role IS NOT NULL THEN
    EXECUTE format('SET LOCAL ROLE %I', v_role);
  END IF;

  IF current_user IS DISTINCT FROM coalesce(v_role, session_user) THEN
    RAISE EXCEPTION 'FAIL: 前提崩れ — % に切り替えたのに current_user が %', p_who, current_user;
  END IF;
  IF auth.uid() IS DISTINCT FROM v_sub THEN
    RAISE EXCEPTION 'FAIL: 前提崩れ — % に切り替えたのに auth.uid() が %', p_who,
      coalesce(auth.uid()::text, 'NULL');
  END IF;
END
$fn$;

-- 記録の INSERT の SQL（値の列は最小限の妥当な値）
--   p_recorded_at: SQL の式（NULL なら now() - interval '1 day'。'NULL' で NULL を送る）
--   p_source     : source の値（NULL なら NULL を送る）
--   p_message    : message_id にするメッセージの名前（NULL なら NULL）
--   p_id         : id の名前（NULL なら W_new / M_new / X_new）
CREATE FUNCTION pg_temp.rw_insert_sql(
  p_tbl         text,
  p_client      text,
  p_source      text,
  p_recorded_at text DEFAULT NULL,
  p_message     text DEFAULT NULL,
  p_id          text DEFAULT NULL
) RETURNS text
LANGUAGE plpgsql
AS $fn$
DECLARE
  v_prefix text := pg_temp.rw_prefix(p_tbl);
BEGIN
  IF pg_temp.rw_id(p_client) IS NULL THEN
    RAISE EXCEPTION 'テストの誤り: 未知の顧客 %', p_client;
  END IF;
  RETURN format('INSERT INTO public.%I (id, client_id, %s, recorded_at, source, message_id) VALUES (%L, %L, %s, %s, %s, %L)',
    p_tbl,
    CASE v_prefix WHEN 'W' THEN 'weight' WHEN 'M' THEN 'meal_type' ELSE 'exercise_type, duration' END,
    pg_temp.rw_id(coalesce(p_id, v_prefix || '_new')),
    pg_temp.rw_id(p_client),
    CASE v_prefix WHEN 'W' THEN '60.5' WHEN 'M' THEN quote_literal('lunch') ELSE quote_literal('walking') || ', 30' END,
    coalesce(p_recorded_at, $q$now() - interval '1 day'$q$),
    coalesce(quote_literal(p_source), 'NULL'),
    pg_temp.rw_id(p_message));
END
$fn$;

--   rw_expect_reject(case, sql, 完全一致候補[])
--     : 例外が出なければ FAIL（ROW_COUNT も表示）。SQLSTATE が 42501 でない、
--       または SQLERRM が候補のどれにも一致しなければ FAIL
--   rw_expect_code(case, sql, 固定コード)  : トリガーによる拒否（SQLERRM 完全一致）
--   rw_expect_denied(case, sql, 表名)      : 権限による拒否（'permission denied for table <表名>' の完全一致）
--   rw_expect_rls(case, sql, 表名)         : RLS の WITH CHECK による拒否（完全一致）
--   rw_expect_state(case, sql, SQLSTATE)   : 42501 以外のエラー（23505 など）
--   rw_expect_rows(case, sql, 期待行数)    : 正規経路・0 行のケース。例外・行数違いは FAIL
--   rw_check(case, 条件, 詳細)             : 値の確認。条件が true でなければ FAIL
CREATE FUNCTION pg_temp.rw_expect_reject(
  p_case  text,
  p_sql   text,
  p_exact text[]
) RETURNS void
LANGUAGE plpgsql
AS $fn$
DECLARE
  v_rows   bigint;
  v_state  text;
  v_msg    text;
  v_raised boolean := false;
BEGIN
  BEGIN
    EXECUTE p_sql;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
  EXCEPTION
    WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
      v_raised := true;
  END;

  IF NOT v_raised THEN
    RAISE EXCEPTION 'FAIL: [%] 拒否されずに実行された (ROW_COUNT=%, current_user=%, auth.uid()=%) SQL: %',
      p_case, v_rows, current_user, coalesce(auth.uid()::text, 'NULL'), p_sql;
  END IF;

  IF v_state IS DISTINCT FROM '42501' OR NOT coalesce(v_msg = ANY (p_exact), false) THEN
    RAISE EXCEPTION 'FAIL: [%] 期待と異なるエラー SQLSTATE=% SQLERRM=% （期待 SQLSTATE=42501 / SQLERRM=%） SQL: %',
      p_case, v_state, v_msg, array_to_string(p_exact, ' または '), p_sql;
  END IF;

  RAISE NOTICE 'OK: [%] 42501 / % で拒否', p_case, v_msg;
END
$fn$;

CREATE FUNCTION pg_temp.rw_expect_code(p_case text, p_sql text, p_code text)
RETURNS void
LANGUAGE plpgsql
AS $fn$
BEGIN
  PERFORM pg_temp.rw_expect_reject(p_case, p_sql, ARRAY[p_code]);
END
$fn$;

CREATE FUNCTION pg_temp.rw_expect_denied(p_case text, p_sql text, p_table text)
RETURNS void
LANGUAGE plpgsql
AS $fn$
BEGIN
  -- 表名まで完全一致にする（'permission denied for function ...' / 'for schema ...' など、
  -- 別の理由の 42501 では通らない）
  PERFORM pg_temp.rw_expect_reject(p_case, p_sql, ARRAY['permission denied for table ' || p_table]);
END
$fn$;

CREATE FUNCTION pg_temp.rw_expect_rls(p_case text, p_sql text, p_table text)
RETURNS void
LANGUAGE plpgsql
AS $fn$
BEGIN
  PERFORM pg_temp.rw_expect_reject(p_case, p_sql,
    ARRAY[format('new row violates row-level security policy for table "%s"', p_table)]);
END
$fn$;

CREATE FUNCTION pg_temp.rw_expect_state(p_case text, p_sql text, p_state text)
RETURNS void
LANGUAGE plpgsql
AS $fn$
DECLARE
  v_rows   bigint;
  v_state  text;
  v_msg    text;
  v_raised boolean := false;
BEGIN
  BEGIN
    EXECUTE p_sql;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
  EXCEPTION
    WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
      v_raised := true;
  END;

  IF NOT v_raised THEN
    RAISE EXCEPTION 'FAIL: [%] エラーにならずに実行された (ROW_COUNT=%) SQL: %', p_case, v_rows, p_sql;
  END IF;
  IF v_state IS DISTINCT FROM p_state THEN
    RAISE EXCEPTION 'FAIL: [%] 期待と異なるエラー SQLSTATE=% SQLERRM=% （期待 SQLSTATE=%） SQL: %',
      p_case, v_state, v_msg, p_state, p_sql;
  END IF;

  RAISE NOTICE 'OK: [%] % / % で失敗', p_case, v_state, v_msg;
END
$fn$;

CREATE FUNCTION pg_temp.rw_expect_rows(p_case text, p_sql text, p_rows bigint)
RETURNS void
LANGUAGE plpgsql
AS $fn$
DECLARE
  v_rows  bigint;
  v_state text;
  v_msg   text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
  EXCEPTION
    WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
      RAISE EXCEPTION 'FAIL: [%] 失敗した SQLSTATE=% SQLERRM=% (current_user=%, auth.uid()=%) SQL: %',
        p_case, v_state, v_msg, current_user, coalesce(auth.uid()::text, 'NULL'), p_sql;
  END;

  IF v_rows IS DISTINCT FROM p_rows THEN
    RAISE EXCEPTION 'FAIL: [%] ROW_COUNT=% （期待 %） SQL: %', p_case, v_rows, p_rows, p_sql;
  END IF;

  RAISE NOTICE 'OK: [%] % 行', p_case, v_rows;
END
$fn$;

CREATE FUNCTION pg_temp.rw_check(p_case text, p_ok boolean, p_detail text)
RETURNS void
LANGUAGE plpgsql
AS $fn$
BEGIN
  IF p_ok IS NOT TRUE THEN
    RAISE EXCEPTION 'FAIL: [%] 期待と異なる: %', p_case, coalesce(p_detail, '(詳細なし)');
  END IF;
  RAISE NOTICE 'OK: [%]', p_case;
END
$fn$;

-- 行の to_jsonb（postgres で呼ぶ。行が無ければ NULL）
CREATE FUNCTION pg_temp.rw_row(p_tbl text, p_id uuid) RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE
  v jsonb;
BEGIN
  PERFORM pg_temp.rw_prefix(p_tbl);
  EXECUTE format('SELECT to_jsonb(t) FROM public.%I t WHERE t.id = $1', p_tbl) INTO v USING p_id;
  RETURN v;
END
$fn$;

-- 試験用の全行（3 表）のスナップショット。postgres で取り、postgres で比べる
CREATE TEMP TABLE rw_snapshot (tbl text NOT NULL, id uuid NOT NULL, row_data jsonb NOT NULL,
                               PRIMARY KEY (tbl, id)) ON COMMIT DROP;

CREATE FUNCTION pg_temp.rw_current_rows() RETURNS TABLE (tbl text, id uuid, row_data jsonb)
LANGUAGE sql STABLE AS $$
  SELECT 'weight_records', w.id, to_jsonb(w) FROM public.weight_records w
   WHERE w.id::text LIKE 'a14e1205-0000-4000-8000-%'
  UNION ALL
  SELECT 'meal_records', m.id, to_jsonb(m) FROM public.meal_records m
   WHERE m.id::text LIKE 'a14e1205-0000-4000-8000-%'
  UNION ALL
  SELECT 'exercise_records', x.id, to_jsonb(x) FROM public.exercise_records x
   WHERE x.id::text LIKE 'a14e1205-0000-4000-8000-%'
$$;

CREATE FUNCTION pg_temp.rw_take_snapshot() RETURNS void LANGUAGE plpgsql AS $fn$
BEGIN
  DELETE FROM pg_temp.rw_snapshot;
  INSERT INTO pg_temp.rw_snapshot SELECT * FROM pg_temp.rw_current_rows();
END
$fn$;

CREATE FUNCTION pg_temp.rw_assert_unchanged(p_case text) RETURNS void LANGUAGE plpgsql AS $fn$
DECLARE
  v_diff text;
  v_n    bigint;
BEGIN
  IF current_user IS DISTINCT FROM session_user THEN
    RAISE EXCEPTION 'テストの誤り: rw_assert_unchanged は postgres で呼ぶ（current_user=%）', current_user;
  END IF;
  SELECT count(*), string_agg(format('%s %s: before=%s after=%s', coalesce(s.tbl, c.tbl), coalesce(s.id, c.id),
                                     coalesce(s.row_data::text, '(無し)'), coalesce(c.row_data::text, '(無し)')), E'\n')
    INTO v_n, v_diff
    FROM pg_temp.rw_snapshot s
    FULL JOIN pg_temp.rw_current_rows() c ON c.tbl = s.tbl AND c.id = s.id
   WHERE s.row_data IS DISTINCT FROM c.row_data;
  IF v_n > 0 THEN
    RAISE EXCEPTION 'FAIL: [%] 拒否のあとに行が変わっている（% 行）:%', p_case, v_n, E'\n' || v_diff;
  END IF;
  SELECT count(*) INTO v_n FROM pg_temp.rw_snapshot;
  RAISE NOTICE 'OK: [%] 試験用の % 行はスナップショットと同じ', p_case, v_n;
END
$fn$;

-- -----------------------------------------------------------------------------
-- 試験データ（postgres として実行。RLS を通らない・ガードの対象外）
-- -----------------------------------------------------------------------------
\echo '--- setup: 試験データ作成'

INSERT INTO auth.users (
  id, instance_id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at,
  raw_app_meta_data, raw_user_meta_data,
  confirmation_token, email_change, email_change_token_new, recovery_token
)
SELECT pg_temp.rw_id(n), '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
       'rwg-test-' || lower(n) || '@example.com', 'x', now(), now(), now(),
       '{"provider":"email","providers":["email"]}', '{}', '', '', '', ''
  FROM unnest(ARRAY['T', 'C', 'D', 'E']) AS n;

INSERT INTO public.trainers (id, name, email) VALUES
  (pg_temp.rw_id('T'), '記録ガードテスト トレーナーT', 'rwg-test-t@example.com');

INSERT INTO public.clients (client_id, name, trainer_id) VALUES
  (pg_temp.rw_id('C'), '記録ガードテスト顧客C', pg_temp.rw_id('T')),
  (pg_temp.rw_id('D'), '記録ガードテスト顧客D', pg_temp.rw_id('T')),
  (pg_temp.rw_id('E'), '記録ガードテスト顧客E', pg_temp.rw_id('T'));

INSERT INTO public.messages (id, sender_id, receiver_id, sender_type, receiver_type, content, created_at) VALUES
  (pg_temp.rw_id('MC'),  pg_temp.rw_id('C'), pg_temp.rw_id('T'), 'client', 'trainer',
   '記録ガードテスト: #体重 62.0kg', now() - interval '2 days'),
  (pg_temp.rw_id('MC2'), pg_temp.rw_id('C'), pg_temp.rw_id('T'), 'client', 'trainer',
   '記録ガードテスト: #体重 64.0kg', now() - interval '40 days');

INSERT INTO public.weight_records (id, client_id, weight, notes, recorded_at, source, message_id, created_at, updated_at)
SELECT pg_temp.rw_id(v.name), pg_temp.rw_id(v.client), v.weight, v.notes, v.recorded_at, v.source,
       pg_temp.rw_id(v.msg), '2026-01-15 00:00:00+00', '2026-01-15 00:00:00+00'
  FROM (VALUES
    ('W_m',    'C', 60.0, 'C のメモ',     now() - interval '2 days',  'manual',    NULL),
    ('W_hk',   'C', 61.0, NULL,           now() - interval '2 days',  'healthkit', NULL),
    ('W_msg',  'C', 62.0, '62.0kg',       now() - interval '2 days',  'message',   'MC'),
    ('W_null', 'C', 63.0, NULL,           now() - interval '2 days',  NULL,        NULL),
    ('W_old',  'C', 64.0, '40 日前',      now() - interval '40 days', 'manual',    NULL),
    ('W_del',  'C', 65.0, NULL,           now() - interval '2 days',  'manual',    NULL),
    ('W_D',    'D', 70.0, 'D のメモ',     now() - interval '2 days',  'manual',    NULL),
    ('W_E',    'E', 80.0, NULL,           now() - interval '2 days',  'manual',    NULL),
    ('W_svc',  'C', 63.5, '63.5kg',       now() - interval '40 days', 'message',   'MC2')
  ) AS v(name, client, weight, notes, recorded_at, source, msg);

INSERT INTO public.meal_records (id, client_id, meal_type, notes, recorded_at, source, message_id, created_at, updated_at)
SELECT pg_temp.rw_id(v.name), pg_temp.rw_id(v.client), v.meal_type, v.notes, v.recorded_at, v.source,
       pg_temp.rw_id(v.msg), '2026-01-15 00:00:00+00', '2026-01-15 00:00:00+00'
  FROM (VALUES
    ('M_m',    'C', 'lunch',     'C のメモ', now() - interval '2 days',  'manual',  NULL),
    ('M_msg',  'C', 'lunch',     'そば',     now() - interval '2 days',  'message', 'MC'),
    ('M_null', 'C', 'dinner',    NULL,       now() - interval '2 days',  NULL,      NULL),
    ('M_del',  'C', 'snack',     NULL,       now() - interval '2 days',  'manual',  NULL),
    ('M_D',    'D', 'breakfast', 'D のメモ', now() - interval '2 days',  'manual',  NULL),
    ('M_E',    'E', 'lunch',     NULL,       now() - interval '2 days',  'manual',  NULL),
    ('M_svc',  'C', 'dinner',    'カレー',   now() - interval '40 days', 'message', 'MC2')
  ) AS v(name, client, meal_type, notes, recorded_at, source, msg);

INSERT INTO public.exercise_records (id, client_id, exercise_type, duration, memo, recorded_at, source, message_id,
                                     created_at, updated_at)
SELECT pg_temp.rw_id(v.name), pg_temp.rw_id(v.client), v.exercise_type, 30, v.memo, v.recorded_at, v.source,
       pg_temp.rw_id(v.msg), '2026-01-15 00:00:00+00', '2026-01-15 00:00:00+00'
  FROM (VALUES
    ('X_m',    'C', 'walking', 'C のメモ', now() - interval '2 days',  'manual',  NULL),
    ('X_msg',  'C', 'running', '5km',      now() - interval '2 days',  'message', 'MC'),
    ('X_null', 'C', 'yoga',    NULL,       now() - interval '2 days',  NULL,      NULL),
    ('X_del',  'C', 'cycling', NULL,       now() - interval '2 days',  'manual',  NULL),
    ('X_D',    'D', 'walking', 'D のメモ', now() - interval '2 days',  'manual',  NULL),
    ('X_E',    'E', 'walking', NULL,       now() - interval '2 days',  'manual',  NULL),
    ('X_svc',  'C', 'running', '3km',      now() - interval '40 days', 'message', 'MC2')
  ) AS v(name, client, exercise_type, memo, recorded_at, source, msg);

DO $$ BEGIN PERFORM pg_temp.rw_take_snapshot(); END $$;

-- =============================================================================
-- [section:A] 前提
-- =============================================================================
\echo '--- case a1: 前提（C・T から見える行）'

DO $$
DECLARE
  v_n int;
BEGIN
  PERFORM pg_temp.rw_as('C');
  SELECT count(*) INTO v_n FROM public.weight_records
   WHERE id IN (pg_temp.rw_id('W_m'), pg_temp.rw_id('W_hk'), pg_temp.rw_id('W_msg'), pg_temp.rw_id('W_null'),
                pg_temp.rw_id('W_old'), pg_temp.rw_id('W_del'), pg_temp.rw_id('W_svc'));
  IF v_n <> 7 THEN
    RAISE EXCEPTION 'FAIL: a1 前提崩れ — C から自分の体重の行が % 行（期待 7）', v_n;
  END IF;
  SELECT count(*) INTO v_n FROM public.meal_records
   WHERE id IN (pg_temp.rw_id('M_m'), pg_temp.rw_id('M_msg'), pg_temp.rw_id('M_null'), pg_temp.rw_id('M_del'),
                pg_temp.rw_id('M_svc'));
  IF v_n <> 5 THEN
    RAISE EXCEPTION 'FAIL: a1 前提崩れ — C から自分の食事の行が % 行（期待 5）', v_n;
  END IF;
  SELECT count(*) INTO v_n FROM public.exercise_records
   WHERE id IN (pg_temp.rw_id('X_m'), pg_temp.rw_id('X_msg'), pg_temp.rw_id('X_null'), pg_temp.rw_id('X_del'),
                pg_temp.rw_id('X_svc'));
  IF v_n <> 5 THEN
    RAISE EXCEPTION 'FAIL: a1 前提崩れ — C から自分の運動の行が % 行（期待 5）', v_n;
  END IF;
  SELECT (SELECT count(*) FROM public.weight_records   WHERE id IN (pg_temp.rw_id('W_D'), pg_temp.rw_id('W_E')))
       + (SELECT count(*) FROM public.meal_records     WHERE id IN (pg_temp.rw_id('M_D'), pg_temp.rw_id('M_E')))
       + (SELECT count(*) FROM public.exercise_records WHERE id IN (pg_temp.rw_id('X_D'), pg_temp.rw_id('X_E')))
    INTO v_n;
  IF v_n <> 0 THEN
    RAISE EXCEPTION 'FAIL: a1 前提崩れ — C から D・E の行が % 行見える', v_n;
  END IF;

  -- T（トレーナー）は顧客の記録を読める（UPDATE / DELETE の 0 行が RLS の UPDATE / DELETE のポリシーによることの前提）
  PERFORM pg_temp.rw_as('T');
  SELECT (SELECT count(*) FROM public.weight_records   WHERE id IN (pg_temp.rw_id('W_m'), pg_temp.rw_id('W_del')))
       + (SELECT count(*) FROM public.meal_records     WHERE id IN (pg_temp.rw_id('M_m'), pg_temp.rw_id('M_del')))
       + (SELECT count(*) FROM public.exercise_records WHERE id IN (pg_temp.rw_id('X_m'), pg_temp.rw_id('X_del')))
    INTO v_n;
  IF v_n <> 6 THEN
    RAISE EXCEPTION 'FAIL: a1 前提崩れ — T から C の行が % 行（期待 6）', v_n;
  END IF;

  PERFORM pg_temp.rw_as('postgres');
  RAISE NOTICE 'OK: a1 C から自分の行（体重 7・食事 5・運動 5）が見え、D・E の行は見えない。T から C の行が見える';
END $$;

-- =============================================================================
-- [section:B] 顧客 C の INSERT の拒否
-- =============================================================================
\echo '--- case b1: source が決まった値でない INSERT が拒否されること (RECORDS_SOURCE_FORBIDDEN)'

DO $$
DECLARE
  t text;
BEGIN
  PERFORM pg_temp.rw_as('C');
  FOREACH t IN ARRAY ARRAY['weight_records', 'meal_records', 'exercise_records'] LOOP
    PERFORM pg_temp.rw_expect_code(format('b1 %s source=message（message_id 付き）', t),
      pg_temp.rw_insert_sql(t, 'C', 'message', NULL, 'MC'), 'RECORDS_SOURCE_FORBIDDEN');
    PERFORM pg_temp.rw_expect_code(format('b1 %s source=message（message_id なし）', t),
      pg_temp.rw_insert_sql(t, 'C', 'message'), 'RECORDS_SOURCE_FORBIDDEN');
    PERFORM pg_temp.rw_expect_code(format('b1 %s source=NULL', t),
      pg_temp.rw_insert_sql(t, 'C', NULL), 'RECORDS_SOURCE_FORBIDDEN');
  END LOOP;
  -- 食事・運動の healthkit（CHECK 制約より先にガードが拒否する）。recorded_at が体重の healthkit の
  -- 上限（今 + 1 日）の内側でも、source の判定が先
  PERFORM pg_temp.rw_expect_code('b1 meal_records source=healthkit',
    pg_temp.rw_insert_sql('meal_records', 'C', 'healthkit'), 'RECORDS_SOURCE_FORBIDDEN');
  PERFORM pg_temp.rw_expect_code('b1 exercise_records source=healthkit',
    pg_temp.rw_insert_sql('exercise_records', 'C', 'healthkit'), 'RECORDS_SOURCE_FORBIDDEN');
  PERFORM pg_temp.rw_expect_code('b1 meal_records source=healthkit recorded_at = now() + 6 時間',
    pg_temp.rw_insert_sql('meal_records', 'C', 'healthkit', $q$now() + interval '6 hours'$q$), 'RECORDS_SOURCE_FORBIDDEN');
  PERFORM pg_temp.rw_expect_code('b1 exercise_records source=healthkit recorded_at = now() + 6 時間',
    pg_temp.rw_insert_sql('exercise_records', 'C', 'healthkit', $q$now() + interval '6 hours'$q$), 'RECORDS_SOURCE_FORBIDDEN');
  PERFORM pg_temp.rw_expect_code('b1 weight_records source=web（CHECK に無い値）',
    pg_temp.rw_insert_sql('weight_records', 'C', 'web'), 'RECORDS_SOURCE_FORBIDDEN');
  PERFORM pg_temp.rw_as('postgres');
END $$;

\echo '--- case b2: message_id を付けた INSERT が拒否されること (RECORDS_MESSAGE_ID_FORBIDDEN)'

DO $$
DECLARE
  t text;
BEGIN
  PERFORM pg_temp.rw_as('C');
  FOREACH t IN ARRAY ARRAY['weight_records', 'meal_records', 'exercise_records'] LOOP
    PERFORM pg_temp.rw_expect_code(format('b2 %s source=manual + message_id（C が送った MC）', t),
      pg_temp.rw_insert_sql(t, 'C', 'manual', NULL, 'MC'), 'RECORDS_MESSAGE_ID_FORBIDDEN');
  END LOOP;
  PERFORM pg_temp.rw_expect_code('b2 weight_records source=healthkit + message_id',
    pg_temp.rw_insert_sql('weight_records', 'C', 'healthkit', NULL, 'MC2'), 'RECORDS_MESSAGE_ID_FORBIDDEN');
  PERFORM pg_temp.rw_as('postgres');
END $$;

\echo '--- case b3: recorded_at が範囲の外の INSERT が拒否されること (RECORDS_RECORDED_AT_OUT_OF_RANGE)'

DO $$
DECLARE
  t    text;
  v_at text;
BEGIN
  PERFORM pg_temp.rw_as('C');
  FOREACH t IN ARRAY ARRAY['weight_records', 'meal_records', 'exercise_records'] LOOP
    FOREACH v_at IN ARRAY ARRAY[
      $q$now() + interval '10 minutes' + interval '1 microsecond'$q$,
      $q$now() + interval '1 day'$q$,
      $q$now() - interval '31 days' - interval '1 microsecond'$q$,
      $q$'infinity'::timestamptz$q$,
      $q$'-infinity'::timestamptz$q$,
      'NULL'
    ] LOOP
      PERFORM pg_temp.rw_expect_code(format('b3 %s recorded_at = %s', t, v_at),
        pg_temp.rw_insert_sql(t, 'C', 'manual', v_at), 'RECORDS_RECORDED_AT_OUT_OF_RANGE');
    END LOOP;
  END LOOP;
  PERFORM pg_temp.rw_as('postgres');
END $$;

\echo '--- case b3: 体重の上限（manual は now() + 10 分・healthkit は now() + 1 日）を超える INSERT が拒否されること'

DO $$
DECLARE
  v_at text;
BEGIN
  PERFORM pg_temp.rw_as('C');
  -- manual の体重の上限は今 + 10 分（healthkit の今 + 1 日は当たらない）
  FOREACH v_at IN ARRAY ARRAY[
    $q$now() + interval '11 minutes'$q$,
    $q$now() + interval '6 hours'$q$,
    $q$now() + interval '23 hours 59 minutes'$q$
  ] LOOP
    PERFORM pg_temp.rw_expect_code(format('b3 weight_records manual recorded_at = %s', v_at),
      pg_temp.rw_insert_sql('weight_records', 'C', 'manual', v_at), 'RECORDS_RECORDED_AT_OUT_OF_RANGE');
  END LOOP;
  -- healthkit の体重の上限は今 + 1 日（アプリがヘルスケアから読む範囲の終わり）。下限は manual と同じ
  FOREACH v_at IN ARRAY ARRAY[
    $q$now() + interval '1 day' + interval '1 microsecond'$q$,
    $q$now() + interval '1 day' + interval '1 minute'$q$,
    $q$now() + interval '2 days'$q$,
    $q$now() - interval '31 days' - interval '1 microsecond'$q$,
    $q$'infinity'::timestamptz$q$,
    'NULL'
  ] LOOP
    PERFORM pg_temp.rw_expect_code(format('b3 weight_records healthkit recorded_at = %s', v_at),
      pg_temp.rw_insert_sql('weight_records', 'C', 'healthkit', v_at), 'RECORDS_RECORDED_AT_OUT_OF_RANGE');
  END LOOP;
  PERFORM pg_temp.rw_as('postgres');
END $$;

\echo '--- case b4: 他人の client_id の INSERT が RLS の WITH CHECK で拒否されること'

DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['weight_records', 'meal_records', 'exercise_records'] LOOP
    PERFORM pg_temp.rw_as('C');
    PERFORM pg_temp.rw_expect_rls(format('b4 C が D の %s を INSERT', t),
      pg_temp.rw_insert_sql(t, 'D', 'manual'), t);
    PERFORM pg_temp.rw_as('T');
    PERFORM pg_temp.rw_expect_rls(format('b4 T が C の %s を INSERT', t),
      pg_temp.rw_insert_sql(t, 'C', 'manual'), t);
  END LOOP;
  PERFORM pg_temp.rw_as('postgres');
END $$;

-- =============================================================================
-- [section:C] 顧客 C の UPDATE の拒否
-- =============================================================================
\echo '--- case c1: 直せない列を 1 列ずつ更新できないこと (RECORDS_COLUMN_LOCKED)'

DO $$
DECLARE
  t text;
  c record;
BEGIN
  PERFORM pg_temp.rw_as('C');
  FOREACH t IN ARRAY ARRAY['weight_records', 'meal_records', 'exercise_records'] LOOP
    FOR c IN
      SELECT * FROM (VALUES
        ('id',         quote_literal(pg_temp.rw_id('Z'))),
        ('client_id',  quote_literal(pg_temp.rw_id('D'))),
        ('source',     quote_literal(CASE WHEN t = 'weight_records' THEN 'healthkit' ELSE 'message' END)),
        ('message_id', quote_literal(pg_temp.rw_id('MC'))),
        ('created_at', quote_literal('2020-01-01 00:00:00+00'))
      ) AS v(col, val)
    LOOP
      PERFORM pg_temp.rw_expect_code(format('c1 %s %s_m の %s', t, pg_temp.rw_prefix(t), c.col),
        format('UPDATE public.%I SET %I = %s WHERE id = %L', t, c.col, c.val, pg_temp.rw_id(pg_temp.rw_prefix(t) || '_m')),
        'RECORDS_COLUMN_LOCKED');
    END LOOP;
  END LOOP;
  PERFORM pg_temp.rw_as('postgres');
END $$;

\echo '--- case c2: 直せる列と直せない列を同時に更新できないこと (RECORDS_COLUMN_LOCKED)'

DO $$
BEGIN
  PERFORM pg_temp.rw_as('C');
  PERFORM pg_temp.rw_expect_code('c2 W_m の notes + source',
    format($sql$UPDATE public.weight_records SET notes = 'c2', source = 'healthkit' WHERE id = %L$sql$,
           pg_temp.rw_id('W_m')),
    'RECORDS_COLUMN_LOCKED');
  PERFORM pg_temp.rw_expect_code('c2 W_m の weight + client_id',
    format('UPDATE public.weight_records SET weight = 61, client_id = %L WHERE id = %L',
           pg_temp.rw_id('D'), pg_temp.rw_id('W_m')),
    'RECORDS_COLUMN_LOCKED');
  PERFORM pg_temp.rw_expect_code('c2 M_m の calories + message_id',
    format('UPDATE public.meal_records SET calories = 500, message_id = %L WHERE id = %L',
           pg_temp.rw_id('MC'), pg_temp.rw_id('M_m')),
    'RECORDS_COLUMN_LOCKED');
  PERFORM pg_temp.rw_expect_code('c2 X_m の memo + created_at',
    format($sql$UPDATE public.exercise_records SET memo = 'c2', created_at = now() WHERE id = %L$sql$,
           pg_temp.rw_id('X_m')),
    'RECORDS_COLUMN_LOCKED');
  -- healthkit の行を manual にする（行の source は直せない列）
  PERFORM pg_temp.rw_expect_code('c2 W_hk の source を manual に',
    format($sql$UPDATE public.weight_records SET source = 'manual' WHERE id = %L$sql$, pg_temp.rw_id('W_hk')),
    'RECORDS_COLUMN_LOCKED');
  PERFORM pg_temp.rw_as('postgres');
END $$;

\echo '--- case c3: message・NULL の行を更新できないこと (RECORDS_UPDATE_FORBIDDEN)'

DO $$
DECLARE
  t   text;
  p   text;
  col text;
BEGIN
  PERFORM pg_temp.rw_as('C');
  FOREACH t IN ARRAY ARRAY['weight_records', 'meal_records', 'exercise_records'] LOOP
    p := pg_temp.rw_prefix(t);
    col := pg_temp.rw_note_col(t);
    PERFORM pg_temp.rw_expect_code(format('c3 %s_msg の %s（直せる列だけ）', p, col),
      format($sql$UPDATE public.%I SET %I = 'c3' WHERE id = %L$sql$, t, col, pg_temp.rw_id(p || '_msg')),
      'RECORDS_UPDATE_FORBIDDEN');
    PERFORM pg_temp.rw_expect_code(format('c3 %s_msg の source = manual と %s', p, col),
      format($sql$UPDATE public.%I SET source = 'manual', %I = 'c3' WHERE id = %L$sql$, t, col, pg_temp.rw_id(p || '_msg')),
      'RECORDS_UPDATE_FORBIDDEN');
    PERFORM pg_temp.rw_expect_code(format('c3 %s_msg の message_id = NULL', p),
      format('UPDATE public.%I SET message_id = NULL WHERE id = %L', t, pg_temp.rw_id(p || '_msg')),
      'RECORDS_UPDATE_FORBIDDEN');
    PERFORM pg_temp.rw_expect_code(format('c3 %s_null の %s', p, col),
      format($sql$UPDATE public.%I SET %I = 'c3' WHERE id = %L$sql$, t, col, pg_temp.rw_id(p || '_null')),
      'RECORDS_UPDATE_FORBIDDEN');
  END LOOP;
  PERFORM pg_temp.rw_as('postgres');
END $$;

\echo '--- case c4: recorded_at を範囲の外へ更新できないこと (RECORDS_RECORDED_AT_OUT_OF_RANGE)'

DO $$
BEGIN
  PERFORM pg_temp.rw_as('C');
  PERFORM pg_temp.rw_expect_code('c4 W_m recorded_at = now() + 1 日',
    format($sql$UPDATE public.weight_records SET recorded_at = now() + interval '1 day' WHERE id = %L$sql$,
           pg_temp.rw_id('W_m')),
    'RECORDS_RECORDED_AT_OUT_OF_RANGE');
  -- 上限は行の source で決まる: manual の行は今 + 10 分（healthkit の行の今 + 1 日は当たらない）
  PERFORM pg_temp.rw_expect_code('c4 W_m recorded_at = now() + 23 時間（manual の行）',
    format($sql$UPDATE public.weight_records SET recorded_at = now() + interval '23 hours' WHERE id = %L$sql$,
           pg_temp.rw_id('W_m')),
    'RECORDS_RECORDED_AT_OUT_OF_RANGE');
  -- source は直せない列なので、行の source と recorded_at を同時に変える UPDATE は列の判定で止まる
  PERFORM pg_temp.rw_expect_code('c4 W_m の source = healthkit と recorded_at = now() + 23 時間',
    format($sql$UPDATE public.weight_records SET source = 'healthkit', recorded_at = now() + interval '23 hours'
                 WHERE id = %L$sql$, pg_temp.rw_id('W_m')),
    'RECORDS_COLUMN_LOCKED');
  -- healthkit の行の上限は今 + 1 日
  PERFORM pg_temp.rw_expect_code('c4 W_hk recorded_at = now() + 1 日 + 1 µs（healthkit の行）',
    format($sql$UPDATE public.weight_records SET recorded_at = now() + interval '1 day' + interval '1 microsecond'
                 WHERE id = %L$sql$, pg_temp.rw_id('W_hk')),
    'RECORDS_RECORDED_AT_OUT_OF_RANGE');
  PERFORM pg_temp.rw_expect_code('c4 W_hk weight + recorded_at = now() + 1 日 + 1 分（取り込みの UPDATE の形）',
    format($sql$UPDATE public.weight_records SET weight = 61.2, recorded_at = now() + interval '1 day' + interval '1 minute'
                 WHERE id = %L$sql$, pg_temp.rw_id('W_hk')),
    'RECORDS_RECORDED_AT_OUT_OF_RANGE');
  PERFORM pg_temp.rw_expect_code('c4 W_hk weight + recorded_at = now() - 32 日（取り込みの UPDATE の形）',
    format($sql$UPDATE public.weight_records SET weight = 61.2, recorded_at = now() - interval '32 days' WHERE id = %L$sql$,
           pg_temp.rw_id('W_hk')),
    'RECORDS_RECORDED_AT_OUT_OF_RANGE');
  PERFORM pg_temp.rw_expect_code('c4 W_old recorded_at = now() - 41 日（範囲の外の行の日時を別の範囲の外へ）',
    format($sql$UPDATE public.weight_records SET recorded_at = now() - interval '41 days' WHERE id = %L$sql$,
           pg_temp.rw_id('W_old')),
    'RECORDS_RECORDED_AT_OUT_OF_RANGE');
  PERFORM pg_temp.rw_expect_code('c4 M_m recorded_at = infinity',
    format($sql$UPDATE public.meal_records SET recorded_at = 'infinity' WHERE id = %L$sql$, pg_temp.rw_id('M_m')),
    'RECORDS_RECORDED_AT_OUT_OF_RANGE');
  PERFORM pg_temp.rw_expect_code('c4 M_m recorded_at = NULL',
    format('UPDATE public.meal_records SET recorded_at = NULL WHERE id = %L', pg_temp.rw_id('M_m')),
    'RECORDS_RECORDED_AT_OUT_OF_RANGE');
  PERFORM pg_temp.rw_expect_code('c4 M_m recorded_at = now() + 23 時間',
    format($sql$UPDATE public.meal_records SET recorded_at = now() + interval '23 hours' WHERE id = %L$sql$,
           pg_temp.rw_id('M_m')),
    'RECORDS_RECORDED_AT_OUT_OF_RANGE');
  PERFORM pg_temp.rw_expect_code('c4 X_m recorded_at = now() + 10 分 + 1 µs',
    format($sql$UPDATE public.exercise_records SET recorded_at = now() + interval '10 minutes' + interval '1 microsecond'
                 WHERE id = %L$sql$, pg_temp.rw_id('X_m')),
    'RECORDS_RECORDED_AT_OUT_OF_RANGE');
  PERFORM pg_temp.rw_expect_code('c4 X_m recorded_at = now() + 23 時間',
    format($sql$UPDATE public.exercise_records SET recorded_at = now() + interval '23 hours' WHERE id = %L$sql$,
           pg_temp.rw_id('X_m')),
    'RECORDS_RECORDED_AT_OUT_OF_RANGE');
  PERFORM pg_temp.rw_as('postgres');
END $$;

\echo '--- case c5: upsert（INSERT ... ON CONFLICT DO UPDATE）でも行・列の決まりが効くこと'

DO $$
BEGIN
  PERFORM pg_temp.rw_as('C');
  PERFORM pg_temp.rw_expect_code('c5 W_msg へ upsert（source = manual）',
    format($sql$INSERT INTO public.weight_records (id, client_id, weight, source) VALUES (%L, %L, 99, 'manual')
                ON CONFLICT (id) DO UPDATE SET weight = EXCLUDED.weight, source = EXCLUDED.source$sql$,
           pg_temp.rw_id('W_msg'), pg_temp.rw_id('C')),
    'RECORDS_UPDATE_FORBIDDEN');
  PERFORM pg_temp.rw_expect_code('c5 M_msg へ upsert（source = manual）',
    format($sql$INSERT INTO public.meal_records (id, client_id, meal_type, source) VALUES (%L, %L, 'snack', 'manual')
                ON CONFLICT (id) DO UPDATE SET meal_type = EXCLUDED.meal_type, source = EXCLUDED.source$sql$,
           pg_temp.rw_id('M_msg'), pg_temp.rw_id('C')),
    'RECORDS_UPDATE_FORBIDDEN');
  PERFORM pg_temp.rw_expect_code('c5 W_m へ upsert（source = healthkit）',
    format($sql$INSERT INTO public.weight_records (id, client_id, weight, source) VALUES (%L, %L, 99, 'healthkit')
                ON CONFLICT (id) DO UPDATE SET weight = EXCLUDED.weight, source = EXCLUDED.source$sql$,
           pg_temp.rw_id('W_m'), pg_temp.rw_id('C')),
    'RECORDS_COLUMN_LOCKED');
  PERFORM pg_temp.rw_as('postgres');
END $$;

\echo '--- case c6: 他人の行・トレーナーの UPDATE が 0 行であること'

DO $$
DECLARE
  t text;
  p text;
BEGIN
  FOREACH t IN ARRAY ARRAY['weight_records', 'meal_records', 'exercise_records'] LOOP
    p := pg_temp.rw_prefix(t);
    PERFORM pg_temp.rw_as('C');
    PERFORM pg_temp.rw_expect_rows(format('c6 C が %s_D を UPDATE', p),
      format($sql$UPDATE public.%I SET %I = 'c6' WHERE id = %L$sql$, t, pg_temp.rw_note_col(t), pg_temp.rw_id(p || '_D')), 0);
    PERFORM pg_temp.rw_as('T');
    PERFORM pg_temp.rw_expect_rows(format('c6 T が %s_m を UPDATE', p),
      format($sql$UPDATE public.%I SET %I = 'c6' WHERE id = %L$sql$, t, pg_temp.rw_note_col(t), pg_temp.rw_id(p || '_m')), 0);
  END LOOP;
  PERFORM pg_temp.rw_as('postgres');
END $$;

-- =============================================================================
-- [section:D] 顧客 C の DELETE の拒否
-- =============================================================================
\echo '--- case d1: manual でない行を DELETE できないこと (RECORDS_DELETE_FORBIDDEN)'

DO $$
DECLARE
  t text;
  p text;
BEGIN
  PERFORM pg_temp.rw_as('C');
  FOREACH t IN ARRAY ARRAY['weight_records', 'meal_records', 'exercise_records'] LOOP
    p := pg_temp.rw_prefix(t);
    PERFORM pg_temp.rw_expect_code(format('d1 %s_msg の DELETE', p),
      format('DELETE FROM public.%I WHERE id = %L', t, pg_temp.rw_id(p || '_msg')), 'RECORDS_DELETE_FORBIDDEN');
    PERFORM pg_temp.rw_expect_code(format('d1 %s_null の DELETE', p),
      format('DELETE FROM public.%I WHERE id = %L', t, pg_temp.rw_id(p || '_null')), 'RECORDS_DELETE_FORBIDDEN');
  END LOOP;
  PERFORM pg_temp.rw_expect_code('d1 W_hk の DELETE',
    format('DELETE FROM public.weight_records WHERE id = %L', pg_temp.rw_id('W_hk')), 'RECORDS_DELETE_FORBIDDEN');
  PERFORM pg_temp.rw_as('postgres');
END $$;

\echo '--- case d2: 他人の行・トレーナーの DELETE が 0 行であること'

DO $$
DECLARE
  t text;
  p text;
BEGIN
  FOREACH t IN ARRAY ARRAY['weight_records', 'meal_records', 'exercise_records'] LOOP
    p := pg_temp.rw_prefix(t);
    PERFORM pg_temp.rw_as('C');
    PERFORM pg_temp.rw_expect_rows(format('d2 C が %s_D を DELETE', p),
      format('DELETE FROM public.%I WHERE id = %L', t, pg_temp.rw_id(p || '_D')), 0);
    PERFORM pg_temp.rw_as('T');
    PERFORM pg_temp.rw_expect_rows(format('d2 T が %s_del を DELETE', p),
      format('DELETE FROM public.%I WHERE id = %L', t, pg_temp.rw_id(p || '_del')), 0);
  END LOOP;
  PERFORM pg_temp.rw_as('postgres');
END $$;

-- =============================================================================
-- [section:E] anon（3 表の INSERT / UPDATE / DELETE の GRANT が無い）
-- =============================================================================
\echo '--- case e1/e2: anon が 3 表に書けないこと (permission denied)'

DO $$
DECLARE
  t   text;
  p   text;
  who text;
BEGIN
  FOREACH who IN ARRAY ARRAY['anon', 'anon:C'] LOOP
    PERFORM pg_temp.rw_as(who);
    FOREACH t IN ARRAY ARRAY['weight_records', 'meal_records', 'exercise_records'] LOOP
      p := pg_temp.rw_prefix(t);
      PERFORM pg_temp.rw_expect_denied(format('%s %s INSERT', CASE who WHEN 'anon' THEN 'e1 anon' ELSE 'e2 anon(クレーム=C)' END, t),
        pg_temp.rw_insert_sql(t, 'C', 'manual'), t);
      PERFORM pg_temp.rw_expect_denied(format('%s %s_m の UPDATE', CASE who WHEN 'anon' THEN 'e1 anon' ELSE 'e2 anon(クレーム=C)' END, p),
        format($sql$UPDATE public.%I SET %I = 'e' WHERE id = %L$sql$, t, pg_temp.rw_note_col(t), pg_temp.rw_id(p || '_m')), t);
      PERFORM pg_temp.rw_expect_denied(format('%s %s_del の DELETE', CASE who WHEN 'anon' THEN 'e1 anon' ELSE 'e2 anon(クレーム=C)' END, p),
        format('DELETE FROM public.%I WHERE id = %L', t, pg_temp.rw_id(p || '_del')), t);
    END LOOP;
  END LOOP;
  PERFORM pg_temp.rw_as('postgres');
END $$;

\echo '--- case e3: anon（クレームなし）の SELECT がエラーにならず 0 行であること'

DO $$
DECLARE
  v_n bigint;
BEGIN
  PERFORM pg_temp.rw_as('anon');
  SELECT (SELECT count(*) FROM public.weight_records   WHERE id::text LIKE 'a14e1205-0000-4000-8000-%')
       + (SELECT count(*) FROM public.meal_records     WHERE id::text LIKE 'a14e1205-0000-4000-8000-%')
       + (SELECT count(*) FROM public.exercise_records WHERE id::text LIKE 'a14e1205-0000-4000-8000-%')
    INTO v_n;
  PERFORM pg_temp.rw_as('postgres');
  IF v_n <> 0 THEN
    RAISE EXCEPTION 'FAIL: e3 anon（クレームなし）から試験用の行が % 行見える', v_n;
  END IF;
  RAISE NOTICE 'OK: e3 anon の SELECT はエラーなし・0 行';
END $$;

-- =============================================================================
-- [section:F] 拒否後の不変
-- =============================================================================
\echo '--- case f1: B〜E の拒否のあと、試験用の全行が変わっていないこと'

DO $$ BEGIN PERFORM pg_temp.rw_as('postgres'); END $$;
DO $$ BEGIN PERFORM pg_temp.rw_assert_unchanged('f1 B〜E のあと'); END $$;

-- =============================================================================
-- [section:H] トリガー層だけ（表の権限を一時的に戻す）
--   本番の構成では anon は GRANT 層（INSERT / UPDATE / DELETE の剥奪）が先に拒否するので、トリガー
--   まで届かない。将来 GRANT ALL（Supabase の既定権限・migration の書き方）で表の権限が戻っても
--   閉じていることを確かめるため、SAVEPOINT の中でだけ anon に 3 表の INSERT / UPDATE / DELETE を戻す
--   （ROLLBACK TO SAVEPOINT で元の権限に戻す）
-- =============================================================================
\echo '--- setup H: anon に 3 表の INSERT / UPDATE / DELETE を一時的に戻す'

DO $$ BEGIN PERFORM pg_temp.rw_as('postgres'); END $$;
SAVEPOINT h;
GRANT INSERT, UPDATE, DELETE ON public.weight_records, public.meal_records, public.exercise_records TO anon;

DO $$
BEGIN
  IF NOT (has_table_privilege('anon', 'public.weight_records', 'INSERT')
          AND has_table_privilege('anon', 'public.meal_records', 'UPDATE')
          AND has_table_privilege('anon', 'public.exercise_records', 'DELETE')) THEN
    RAISE EXCEPTION 'FAIL: setup H 前提崩れ — 一時的な GRANT が効いていない';
  END IF;
END $$;

\echo '--- case h1〜h3: anon の書き込みがトリガー（ANON_WRITE_FORBIDDEN）か RLS（0 行）で止まること'

DO $$
DECLARE
  t text;
  p text;
BEGIN
  FOREACH t IN ARRAY ARRAY['weight_records', 'meal_records', 'exercise_records'] LOOP
    p := pg_temp.rw_prefix(t);
    -- h1: クレームなし。BEFORE トリガーは RLS の WITH CHECK より先に動く
    PERFORM pg_temp.rw_as('anon');
    PERFORM pg_temp.rw_expect_code(format('h1 anon %s INSERT', t),
      pg_temp.rw_insert_sql(t, 'C', 'manual'), 'ANON_WRITE_FORBIDDEN');
    -- h2: 顧客用のポリシーは TO public なので、クレームがあると行がトリガーまで届く
    PERFORM pg_temp.rw_as('anon:C');
    PERFORM pg_temp.rw_expect_code(format('h2 anon(クレーム=C) %s_m の UPDATE', p),
      format($sql$UPDATE public.%I SET %I = 'h' WHERE id = %L$sql$, t, pg_temp.rw_note_col(t), pg_temp.rw_id(p || '_m')),
      'ANON_WRITE_FORBIDDEN');
    PERFORM pg_temp.rw_expect_code(format('h2 anon(クレーム=C) %s_del の DELETE', p),
      format('DELETE FROM public.%I WHERE id = %L', t, pg_temp.rw_id(p || '_del')),
      'ANON_WRITE_FORBIDDEN');
    -- h3: クレームなし（auth.uid() が NULL）の UPDATE / DELETE は RLS で 0 行
    PERFORM pg_temp.rw_as('anon');
    PERFORM pg_temp.rw_expect_rows(format('h3 anon %s_m の UPDATE', p),
      format($sql$UPDATE public.%I SET %I = 'h' WHERE id = %L$sql$, t, pg_temp.rw_note_col(t), pg_temp.rw_id(p || '_m')), 0);
    PERFORM pg_temp.rw_expect_rows(format('h3 anon %s_del の DELETE', p),
      format('DELETE FROM public.%I WHERE id = %L', t, pg_temp.rw_id(p || '_del')), 0);
  END LOOP;
  PERFORM pg_temp.rw_as('postgres');
END $$;

\echo '--- case h4: H のあと行が変わっておらず、SAVEPOINT で戻すと権限が元に戻ること'

DO $$ BEGIN PERFORM pg_temp.rw_as('postgres'); END $$;
DO $$ BEGIN PERFORM pg_temp.rw_assert_unchanged('h4 H のあと'); END $$;
ROLLBACK TO SAVEPOINT h;

DO $$
BEGIN
  IF has_any_column_privilege('anon', 'public.weight_records', 'INSERT')
     OR has_any_column_privilege('anon', 'public.meal_records', 'UPDATE')
     OR has_table_privilege('anon', 'public.exercise_records', 'DELETE') THEN
    RAISE EXCEPTION 'FAIL: h4 SAVEPOINT で戻した後も一時的な GRANT が残っている';
  END IF;
  RAISE NOTICE 'OK: h4 一時的な GRANT は元に戻った';
END $$;

-- -----------------------------------------------------------------------------
-- ケース h5: 3 表以外の表に付けたときに顧客の書き込みを通さないこと（fail closed）
--   public の別の表と、別のスキーマの同じ名前の表（weight_records）にガードのトリガーを付ける。
--   SAVEPOINT で戻す
-- -----------------------------------------------------------------------------
\echo '--- case h5: 3 表以外の表では顧客の INSERT が RECORDS_GUARD_UNKNOWN_TABLE になること'

DO $$ BEGIN PERFORM pg_temp.rw_as('postgres'); END $$;
SAVEPOINT h5;

CREATE TABLE public.records_guard_probe (LIKE public.weight_records INCLUDING DEFAULTS);
CREATE TRIGGER records_guard_probe_guard_write
  BEFORE INSERT OR UPDATE OR DELETE ON public.records_guard_probe
  FOR EACH ROW EXECUTE FUNCTION public.records_guard_write();
CREATE SCHEMA records_guard_probe;
CREATE TABLE records_guard_probe.weight_records (LIKE public.weight_records INCLUDING DEFAULTS);
CREATE TRIGGER weight_records_guard_write
  BEFORE INSERT OR UPDATE OR DELETE ON records_guard_probe.weight_records
  FOR EACH ROW EXECUTE FUNCTION public.records_guard_write();
GRANT USAGE ON SCHEMA records_guard_probe TO authenticated;
GRANT INSERT ON public.records_guard_probe, records_guard_probe.weight_records TO authenticated;

DO $$
DECLARE
  v_tbl text;
BEGIN
  FOREACH v_tbl IN ARRAY ARRAY['public.records_guard_probe', 'records_guard_probe.weight_records'] LOOP
    PERFORM pg_temp.rw_as('C');
    PERFORM pg_temp.rw_expect_code(format('h5 C が %s に INSERT', v_tbl),
      format($sql$INSERT INTO %s (client_id, weight, source) VALUES (%L, 60, 'manual')$sql$, v_tbl, pg_temp.rw_id('C')),
      'RECORDS_GUARD_UNKNOWN_TABLE');
    PERFORM pg_temp.rw_as('postgres');
    PERFORM pg_temp.rw_expect_rows(format('h5 postgres が %s に INSERT（素通し）', v_tbl),
      format($sql$INSERT INTO %s (client_id, weight, source) VALUES (%L, 60, 'manual')$sql$, v_tbl, pg_temp.rw_id('C')), 1);
  END LOOP;
END $$;

ROLLBACK TO SAVEPOINT h5;

DO $$
BEGIN
  IF to_regclass('public.records_guard_probe') IS NOT NULL
     OR to_regnamespace('records_guard_probe') IS NOT NULL THEN
    RAISE EXCEPTION 'FAIL: h5 SAVEPOINT で戻した後も試しの表が残っている';
  END IF;
  RAISE NOTICE 'OK: h5 試しの表は元に戻った';
END $$;

-- =============================================================================
-- [section:I] 正規経路（回帰確認）
-- =============================================================================
\echo '--- case i1: ヘルスケアの体重の取り込みの INSERT（境目の recorded_at を含む）が通ること'

DO $$
DECLARE
  v_id uuid;
  v    jsonb;
BEGIN
  PERFORM pg_temp.rw_as('C');
  -- health_sync_provider.dart → weight_repository.dart の createWeightRecordWithSource と同じ列
  -- （id は送らない。.select().single() = RETURNING）
  BEGIN
    INSERT INTO public.weight_records (client_id, weight, notes, recorded_at, source)
    VALUES (pg_temp.rw_id('C'), 65.2, NULL, now() - interval '29 days', 'healthkit')
    RETURNING id INTO v_id;
  EXCEPTION
    WHEN OTHERS THEN
      RAISE EXCEPTION 'FAIL: [i1 ヘルスケアの取り込みの INSERT] 失敗した SQLSTATE=% SQLERRM=%', SQLSTATE, SQLERRM;
  END;
  RAISE NOTICE 'OK: [i1 ヘルスケアの取り込みの INSERT（29 日前）] 1 行';
  PERFORM pg_temp.rw_expect_rows('i1 healthkit recorded_at = now() - 31 日（下の境目）',
    pg_temp.rw_insert_sql('weight_records', 'C', 'healthkit', $q$now() - interval '31 days'$q$, NULL, 'W_lo'), 1);
  PERFORM pg_temp.rw_expect_rows('i1 manual recorded_at = now() + 10 分（上の境目）',
    pg_temp.rw_insert_sql('weight_records', 'C', 'manual', $q$now() + interval '10 minutes'$q$, NULL, 'W_hi'), 1);
  PERFORM pg_temp.rw_as('postgres');

  v := pg_temp.rw_row('weight_records', v_id);
  PERFORM pg_temp.rw_check('i1 取り込みの行の値（source = healthkit・created_at / updated_at = now()）',
    v->>'source' = 'healthkit' AND (v->>'weight')::numeric = 65.2 AND v->'message_id' = 'null'::jsonb
    AND (v->>'recorded_at')::timestamptz = now() - interval '29 days'
    AND (v->>'created_at')::timestamptz = now() AND (v->>'updated_at')::timestamptz = now(),
    coalesce(v::text, '(行が無い)'));
  v := pg_temp.rw_row('weight_records', pg_temp.rw_id('W_lo'));
  PERFORM pg_temp.rw_check('i1 W_lo の recorded_at = now() - 31 日',
    (v->>'recorded_at')::timestamptz = now() - interval '31 days', coalesce(v::text, '(行が無い)'));
  v := pg_temp.rw_row('weight_records', pg_temp.rw_id('W_hi'));
  PERFORM pg_temp.rw_check('i1 W_hi の recorded_at = now() + 10 分',
    (v->>'recorded_at')::timestamptz = now() + interval '10 minutes', coalesce(v::text, '(行が無い)'));
END $$;

\echo '--- case i1: ヘルスケアの体重の取り込みは recorded_at が now() + 1 日まで入ること（日付の終わりの時刻のサンプル）'

DO $$
DECLARE
  r    record;
  v    jsonb;
  v_at timestamptz;
BEGIN
  -- その日の記録に日付の終わりの時刻（23:59 JST）を付けるアプリがあり、アプリはそのために「今 + 1 日」まで
  -- 読む（health_repository.dart の getWeightData）。そのサンプルが当日の同期で入ること
  FOR r IN
    SELECT * FROM (VALUES
      ('W_hk6h',   'now() + 6 時間',          $q$now() + interval '6 hours'$q$),
      ('W_hk2359', 'now() + 23 時間 59 分',   $q$now() + interval '23 hours 59 minutes'$q$),
      ('W_hk1d',   'now() + 1 日（上の境目）', $q$now() + interval '1 day'$q$),
      ('W_hkeod',  '今日の 23:59 JST',
       $q$(date_trunc('day', now() AT TIME ZONE 'Asia/Tokyo') + interval '23 hours 59 minutes') AT TIME ZONE 'Asia/Tokyo'$q$)
    ) AS x(name, label, at_sql)
  LOOP
    PERFORM pg_temp.rw_as('C');
    PERFORM pg_temp.rw_expect_rows(format('i1 healthkit recorded_at = %s', r.label),
      pg_temp.rw_insert_sql('weight_records', 'C', 'healthkit', r.at_sql, NULL, r.name), 1);
    PERFORM pg_temp.rw_as('postgres');
    EXECUTE format('SELECT %s', r.at_sql) INTO v_at;
    v := pg_temp.rw_row('weight_records', pg_temp.rw_id(r.name));
    PERFORM pg_temp.rw_check(format('i1 %s の値（source = healthkit・recorded_at = %s のまま・created_at / updated_at = now()）',
                                    r.name, r.label),
      v->>'source' = 'healthkit' AND v->'message_id' = 'null'::jsonb
      AND (v->>'recorded_at')::timestamptz = v_at
      AND (v->>'created_at')::timestamptz = now() AND (v->>'updated_at')::timestamptz = now(),
      coalesce(v::text, '(行が無い)'));
  END LOOP;
END $$;

\echo '--- case i2: ヘルスケアの取り込みの UPDATE（{weight, recorded_at}）が通ること'

DO $$
DECLARE
  v jsonb;
BEGIN
  PERFORM pg_temp.rw_as('C');
  -- 値の変わった日の更新（updateWeightRecord: weight と recorded_at = サンプルの時刻）。
  -- healthkit の行の上限も今 + 1 日（日付の終わりの時刻のサンプルで直す形）
  PERFORM pg_temp.rw_expect_rows('i2 W_hk weight + recorded_at = now() + 23 時間',
    format($sql$UPDATE public.weight_records SET weight = 61.3, recorded_at = now() + interval '23 hours' WHERE id = %L$sql$,
           pg_temp.rw_id('W_hk')), 1);
  PERFORM pg_temp.rw_as('postgres');
  v := pg_temp.rw_row('weight_records', pg_temp.rw_id('W_hk'));
  PERFORM pg_temp.rw_check('i2 W_hk の値（weight = 61.3・recorded_at = now() + 23 時間・updated_at = now()）',
    (v->>'weight')::numeric = 61.3 AND (v->>'recorded_at')::timestamptz = now() + interval '23 hours'
    AND (v->>'updated_at')::timestamptz = now(),
    coalesce(v::text, '(行が無い)'));
  PERFORM pg_temp.rw_as('C');
  PERFORM pg_temp.rw_expect_rows('i2 W_hk recorded_at = now() + 1 日（上の境目）',
    format($sql$UPDATE public.weight_records SET recorded_at = now() + interval '1 day' WHERE id = %L$sql$,
           pg_temp.rw_id('W_hk')), 1);
  PERFORM pg_temp.rw_as('postgres');
  v := pg_temp.rw_row('weight_records', pg_temp.rw_id('W_hk'));
  PERFORM pg_temp.rw_check('i2 W_hk の recorded_at = now() + 1 日',
    (v->>'recorded_at')::timestamptz = now() + interval '1 day', coalesce(v::text, '(行が無い)'));
  PERFORM pg_temp.rw_as('C');
  PERFORM pg_temp.rw_expect_rows('i2 W_hk weight + recorded_at（時刻が変わる）',
    format($sql$UPDATE public.weight_records SET weight = 61.5, recorded_at = now() - interval '3 days' WHERE id = %L$sql$,
           pg_temp.rw_id('W_hk')), 1);
  PERFORM pg_temp.rw_expect_rows('i2 W_hk weight + recorded_at（同じ時刻）',
    format($sql$UPDATE public.weight_records SET weight = 61.6, recorded_at = now() - interval '3 days' WHERE id = %L$sql$,
           pg_temp.rw_id('W_hk')), 1);
  PERFORM pg_temp.rw_as('postgres');

  v := pg_temp.rw_row('weight_records', pg_temp.rw_id('W_hk'));
  PERFORM pg_temp.rw_check('i2 W_hk の値（weight・recorded_at・updated_at = now()、source・created_at は不変）',
    (v->>'weight')::numeric = 61.6 AND (v->>'recorded_at')::timestamptz = now() - interval '3 days'
    AND v->>'source' = 'healthkit' AND (v->>'created_at')::timestamptz = '2026-01-15 00:00:00+00'
    AND (v->>'updated_at')::timestamptz = now(),
    coalesce(v::text, '(行が無い)'));
END $$;

\echo '--- case i3: 10.2 の直接記録の INSERT（id をアプリが決める）が通り、created_at / updated_at がサーバーの時刻になること'

DO $$
BEGIN
  PERFORM pg_temp.rw_as('C');
  PERFORM pg_temp.rw_expect_rows('i3 体重 W_ins（recorded_at 省略・created_at / updated_at に過去の値）',
    format($sql$INSERT INTO public.weight_records (id, client_id, weight, notes, source, created_at, updated_at)
                VALUES (%L, %L, 62.3, '10.2 の直接記録', 'manual', '2020-01-01 00:00:00+00', '2020-01-01 00:00:00+00')$sql$,
           pg_temp.rw_id('W_ins'), pg_temp.rw_id('C')), 1);
  PERFORM pg_temp.rw_expect_rows('i3 体重 W_ins2（過去の日時）',
    format($sql$INSERT INTO public.weight_records (id, client_id, weight, notes, recorded_at, source)
                VALUES (%L, %L, 62.1, NULL, now() - interval '3 days', 'manual')$sql$,
           pg_temp.rw_id('W_ins2'), pg_temp.rw_id('C')), 1);
  PERFORM pg_temp.rw_expect_rows('i3 食事 M_ins（recorded_at 省略・値の列すべて・created_at / updated_at に過去の値）',
    format($sql$INSERT INTO public.meal_records (id, client_id, meal_type, notes, images, calories, protein_g, fat_g, carbs_g,
                                                 estimated_by_ai, ai_foods, ai_source, source, created_at, updated_at)
                VALUES (%L, %L, 'breakfast', '10.2 の直接記録', ARRAY['https://example.com/meal.jpg'], 520, 25, 15, 70,
                        true, '[{"name":"おにぎり"}]', 'gemini', 'manual',
                        '2020-01-01 00:00:00+00', '2020-01-01 00:00:00+00')$sql$,
           pg_temp.rw_id('M_ins'), pg_temp.rw_id('C')), 1);
  PERFORM pg_temp.rw_expect_rows('i3 食事 M_ins2（過去の日時）',
    format($sql$INSERT INTO public.meal_records (id, client_id, meal_type, notes, recorded_at, source)
                VALUES (%L, %L, 'dinner', NULL, now() - interval '3 days', 'manual')$sql$,
           pg_temp.rw_id('M_ins2'), pg_temp.rw_id('C')), 1);
  PERFORM pg_temp.rw_expect_rows('i3 運動 X_ins（recorded_at 省略・値の列すべて・created_at / updated_at に過去の値）',
    format($sql$INSERT INTO public.exercise_records (id, client_id, exercise_type, memo, images, duration, distance, calories,
                                                     source, created_at, updated_at)
                VALUES (%L, %L, 'running', '10.2 の直接記録', ARRAY['https://example.com/run.jpg'], 40, 6.2, 380,
                        'manual', '2020-01-01 00:00:00+00', '2020-01-01 00:00:00+00')$sql$,
           pg_temp.rw_id('X_ins'), pg_temp.rw_id('C')), 1);
  PERFORM pg_temp.rw_expect_rows('i3 運動 X_ins2（過去の日時・source 省略 = 既定の manual）',
    format($sql$INSERT INTO public.exercise_records (id, client_id, exercise_type, duration, recorded_at)
                VALUES (%L, %L, 'walking', 20, now() - interval '3 days')$sql$,
           pg_temp.rw_id('X_ins2'), pg_temp.rw_id('C')), 1);
  PERFORM pg_temp.rw_as('postgres');
END $$;

DO $$
DECLARE
  r record;
  v jsonb;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      ('weight_records',   'W_ins',  true),
      ('weight_records',   'W_ins2', false),
      ('meal_records',     'M_ins',  true),
      ('meal_records',     'M_ins2', false),
      ('exercise_records', 'X_ins',  true),
      ('exercise_records', 'X_ins2', false)
    ) AS x(tbl, name, at_now)
  LOOP
    v := pg_temp.rw_row(r.tbl, pg_temp.rw_id(r.name));
    PERFORM pg_temp.rw_check(format('i3 %s の値（created_at / updated_at = now()・recorded_at = %s）', r.name,
                                    CASE WHEN r.at_now THEN 'now()' ELSE '送った値' END),
      v->>'client_id' = pg_temp.rw_id('C')::text
      AND v->>'source' = 'manual' AND v->'message_id' = 'null'::jsonb
      AND (v->>'created_at')::timestamptz = now() AND (v->>'updated_at')::timestamptz = now()
      AND (v->>'recorded_at')::timestamptz = CASE WHEN r.at_now THEN now() ELSE now() - interval '3 days' END,
      coalesce(v::text, '(行が無い)'));
  END LOOP;
  v := pg_temp.rw_row('meal_records', pg_temp.rw_id('M_ins'));
  PERFORM pg_temp.rw_check('i3 M_ins の値の列（images・PFC・AI の列）',
    v->'images' = '["https://example.com/meal.jpg"]'::jsonb AND (v->>'calories')::numeric = 520
    AND (v->>'protein_g')::numeric = 25 AND (v->>'fat_g')::numeric = 15 AND (v->>'carbs_g')::numeric = 70
    AND (v->>'estimated_by_ai')::boolean AND v->'ai_foods' = '[{"name":"おにぎり"}]'::jsonb AND v->>'ai_source' = 'gemini',
    coalesce(v::text, '(行が無い)'));
END $$;

\echo '--- case i4: 同じ id でもう一度 INSERT すると 23505 になること（アプリの再送の判定）'

DO $$
BEGIN
  PERFORM pg_temp.rw_as('C');
  PERFORM pg_temp.rw_expect_state('i4 体重 W_ins をもう一度',
    pg_temp.rw_insert_sql('weight_records', 'C', 'manual', NULL, NULL, 'W_ins'), '23505');
  PERFORM pg_temp.rw_expect_state('i4 食事 M_ins をもう一度',
    pg_temp.rw_insert_sql('meal_records', 'C', 'manual', NULL, NULL, 'M_ins'), '23505');
  PERFORM pg_temp.rw_expect_state('i4 運動 X_ins をもう一度',
    pg_temp.rw_insert_sql('exercise_records', 'C', 'manual', NULL, NULL, 'X_ins'), '23505');
  PERFORM pg_temp.rw_as('postgres');
END $$;

\echo '--- case i5: 直せる列をすべて更新できること（直せない列は不変・updated_at は now()）'

DO $$
DECLARE
  t text;
  v jsonb;
BEGIN
  PERFORM pg_temp.rw_as('C');
  PERFORM pg_temp.rw_expect_rows('i5 W_m の直せる列すべて',
    format($sql$UPDATE public.weight_records
                   SET weight = 59.8, notes = 'i5 更新', recorded_at = now() - interval '1 day'
                 WHERE id = %L$sql$, pg_temp.rw_id('W_m')), 1);
  PERFORM pg_temp.rw_expect_rows('i5 M_m の直せる列すべて',
    format($sql$UPDATE public.meal_records
                   SET meal_type = 'dinner', notes = 'i5 更新', images = ARRAY['https://example.com/a.jpg'],
                       calories = 640, protein_g = 30.5, fat_g = 20, carbs_g = 80, estimated_by_ai = true,
                       ai_foods = '[{"name":"カレー"}]', ai_source = 'gemini', recorded_at = now() - interval '1 day'
                 WHERE id = %L$sql$, pg_temp.rw_id('M_m')), 1);
  PERFORM pg_temp.rw_expect_rows('i5 X_m の直せる列すべて',
    format($sql$UPDATE public.exercise_records
                   SET exercise_type = 'running', memo = 'i5 更新', images = ARRAY['https://example.com/b.jpg'],
                       duration = 45, distance = 7.5, calories = 420, recorded_at = now() - interval '1 day'
                 WHERE id = %L$sql$, pg_temp.rw_id('X_m')), 1);
  PERFORM pg_temp.rw_as('postgres');

  v := pg_temp.rw_row('weight_records', pg_temp.rw_id('W_m'));
  PERFORM pg_temp.rw_check('i5 W_m の値',
    (v->>'weight')::numeric = 59.8 AND v->>'notes' = 'i5 更新'
    AND (v->>'recorded_at')::timestamptz = now() - interval '1 day',
    coalesce(v::text, '(行が無い)'));
  v := pg_temp.rw_row('meal_records', pg_temp.rw_id('M_m'));
  PERFORM pg_temp.rw_check('i5 M_m の値',
    v->>'meal_type' = 'dinner' AND v->>'notes' = 'i5 更新' AND v->'images' = '["https://example.com/a.jpg"]'::jsonb
    AND (v->>'calories')::numeric = 640 AND (v->>'protein_g')::numeric = 30.5 AND (v->>'fat_g')::numeric = 20
    AND (v->>'carbs_g')::numeric = 80 AND (v->>'estimated_by_ai')::boolean
    AND v->'ai_foods' = '[{"name":"カレー"}]'::jsonb AND v->>'ai_source' = 'gemini'
    AND (v->>'recorded_at')::timestamptz = now() - interval '1 day',
    coalesce(v::text, '(行が無い)'));
  v := pg_temp.rw_row('exercise_records', pg_temp.rw_id('X_m'));
  PERFORM pg_temp.rw_check('i5 X_m の値',
    v->>'exercise_type' = 'running' AND v->>'memo' = 'i5 更新' AND v->'images' = '["https://example.com/b.jpg"]'::jsonb
    AND (v->>'duration')::int = 45 AND (v->>'distance')::numeric = 7.5 AND (v->>'calories')::numeric = 420
    AND (v->>'recorded_at')::timestamptz = now() - interval '1 day',
    coalesce(v::text, '(行が無い)'));

  -- 直せない列は不変・updated_at は now()
  FOREACH t IN ARRAY ARRAY['weight_records', 'meal_records', 'exercise_records'] LOOP
    v := pg_temp.rw_row(t, pg_temp.rw_id(pg_temp.rw_prefix(t) || '_m'));
    PERFORM pg_temp.rw_check(format('i5 %s_m の直せない列は不変・updated_at = now()', pg_temp.rw_prefix(t)),
      v->>'id' = pg_temp.rw_id(pg_temp.rw_prefix(t) || '_m')::text AND v->>'client_id' = pg_temp.rw_id('C')::text
      AND v->>'source' = 'manual' AND v->'message_id' = 'null'::jsonb
      AND (v->>'created_at')::timestamptz = '2026-01-15 00:00:00+00' AND (v->>'updated_at')::timestamptz = now(),
      coalesce(v::text, '(行が無い)'));
  END LOOP;
END $$;

\echo '--- case i6: updated_at を送っても now() になること（トリガーの順によらない）'

DO $$
DECLARE
  t text;
  v jsonb;
BEGIN
  FOREACH t IN ARRAY ARRAY['weight_records', 'meal_records', 'exercise_records'] LOOP
    PERFORM pg_temp.rw_as('C');
    PERFORM pg_temp.rw_expect_rows(format('i6 %s_m の %s + updated_at', pg_temp.rw_prefix(t), pg_temp.rw_note_col(t)),
      format($sql$UPDATE public.%I SET %I = 'i6', updated_at = '2020-01-01 00:00:00+00' WHERE id = %L$sql$,
             t, pg_temp.rw_note_col(t), pg_temp.rw_id(pg_temp.rw_prefix(t) || '_m')), 1);
    PERFORM pg_temp.rw_as('postgres');
    v := pg_temp.rw_row(t, pg_temp.rw_id(pg_temp.rw_prefix(t) || '_m'));
    PERFORM pg_temp.rw_check(format('i6 %s_m の updated_at = now()', pg_temp.rw_prefix(t)),
      (v->>'updated_at')::timestamptz = now() AND v->>pg_temp.rw_note_col(t) = 'i6',
      coalesce(v::text, '(行が無い)'));
  END LOOP;
END $$;

-- set_updated_at を止めても、ガードだけで updated_at が now() になること（SAVEPOINT で戻す）
DO $$ BEGIN PERFORM pg_temp.rw_as('postgres'); END $$;
SAVEPOINT i6;
ALTER TABLE public.weight_records   DISABLE TRIGGER set_updated_at;
ALTER TABLE public.meal_records     DISABLE TRIGGER set_updated_at;
ALTER TABLE public.exercise_records DISABLE TRIGGER set_updated_at;

DO $$
DECLARE
  t text;
  v jsonb;
BEGIN
  FOREACH t IN ARRAY ARRAY['weight_records', 'meal_records', 'exercise_records'] LOOP
    PERFORM pg_temp.rw_as('C');
    PERFORM pg_temp.rw_expect_rows(format('i6 set_updated_at なし %s_m の %s + updated_at', pg_temp.rw_prefix(t), pg_temp.rw_note_col(t)),
      format($sql$UPDATE public.%I SET %I = 'i6b', updated_at = '2020-01-01 00:00:00+00' WHERE id = %L$sql$,
             t, pg_temp.rw_note_col(t), pg_temp.rw_id(pg_temp.rw_prefix(t) || '_m')), 1);
    PERFORM pg_temp.rw_as('postgres');
    v := pg_temp.rw_row(t, pg_temp.rw_id(pg_temp.rw_prefix(t) || '_m'));
    PERFORM pg_temp.rw_check(format('i6 set_updated_at なし %s_m の updated_at = now()（ガードが決める）', pg_temp.rw_prefix(t)),
      (v->>'updated_at')::timestamptz = now() AND v->>pg_temp.rw_note_col(t) = 'i6b',
      coalesce(v::text, '(行が無い)'));
  END LOOP;
END $$;

ROLLBACK TO SAVEPOINT i6;

\echo '--- case i7: 直せない列に今と同じ値を送る UPDATE（行の全列を送る PATCH の形）が通ること'

DO $$
DECLARE
  t text;
  p text;
BEGIN
  PERFORM pg_temp.rw_as('C');
  FOREACH t IN ARRAY ARRAY['weight_records', 'meal_records', 'exercise_records'] LOOP
    p := pg_temp.rw_prefix(t);
    PERFORM pg_temp.rw_expect_rows(format('i7 %s_m の id / client_id / source / message_id / created_at を同じ値で', p),
      format($sql$UPDATE public.%I
                     SET id = %L, client_id = %L, source = 'manual', message_id = NULL,
                         created_at = '2026-01-15 00:00:00+00', %I = 'i7'
                   WHERE id = %L$sql$,
             t, pg_temp.rw_id(p || '_m'), pg_temp.rw_id('C'), pg_temp.rw_note_col(t), pg_temp.rw_id(p || '_m')), 1);
  END LOOP;
  PERFORM pg_temp.rw_as('postgres');
END $$;

\echo '--- case i8: recorded_at が 31 日より前の行の、recorded_at を変えない UPDATE が通ること'

DO $$
DECLARE
  v jsonb;
BEGIN
  PERFORM pg_temp.rw_as('C');
  PERFORM pg_temp.rw_expect_rows('i8 W_old の notes',
    format($sql$UPDATE public.weight_records SET notes = 'i8' WHERE id = %L$sql$, pg_temp.rw_id('W_old')), 1);
  PERFORM pg_temp.rw_expect_rows('i8 W_old の weight + 同じ recorded_at（取り込みの UPDATE の形）',
    format($sql$UPDATE public.weight_records SET weight = 64.5, recorded_at = now() - interval '40 days' WHERE id = %L$sql$,
           pg_temp.rw_id('W_old')), 1);
  PERFORM pg_temp.rw_as('postgres');
  v := pg_temp.rw_row('weight_records', pg_temp.rw_id('W_old'));
  PERFORM pg_temp.rw_check('i8 W_old の値',
    v->>'notes' = 'i8' AND (v->>'weight')::numeric = 64.5
    AND (v->>'recorded_at')::timestamptz = now() - interval '40 days',
    coalesce(v::text, '(行が無い)'));
END $$;

\echo '--- case i9: manual の行を DELETE できること'

DO $$
DECLARE
  t   text;
  v_n bigint;
BEGIN
  PERFORM pg_temp.rw_as('C');
  FOREACH t IN ARRAY ARRAY['weight_records', 'meal_records', 'exercise_records'] LOOP
    PERFORM pg_temp.rw_expect_rows(format('i9 %s_del の DELETE', pg_temp.rw_prefix(t)),
      format('DELETE FROM public.%I WHERE id = %L', t, pg_temp.rw_id(pg_temp.rw_prefix(t) || '_del')), 1);
  END LOOP;
  PERFORM pg_temp.rw_expect_rows('i9 i3 で入れた W_ins の DELETE',
    format('DELETE FROM public.weight_records WHERE id = %L', pg_temp.rw_id('W_ins')), 1);
  PERFORM pg_temp.rw_as('postgres');
  SELECT (SELECT count(*) FROM public.weight_records   WHERE id IN (pg_temp.rw_id('W_del'), pg_temp.rw_id('W_ins')))
       + (SELECT count(*) FROM public.meal_records     WHERE id = pg_temp.rw_id('M_del'))
       + (SELECT count(*) FROM public.exercise_records WHERE id = pg_temp.rw_id('X_del'))
    INTO v_n;
  PERFORM pg_temp.rw_check('i9 消した行が残っていない', v_n = 0, format('%s 行残っている', v_n));
END $$;

\echo '--- case i10: service_role の parse-message-tags（メッセージの編集: DELETE → INSERT）が通ること'

DO $$
DECLARE
  t     text;
  v_at  timestamptz;
  v     jsonb;
  v_n   bigint;
BEGIN
  SELECT m.created_at INTO v_at FROM public.messages m WHERE m.id = pg_temp.rw_id('MC2');

  PERFORM pg_temp.rw_as('service_role');
  -- 編集の UPDATE イベント: message_id で 3 表を DELETE（PostgREST の delete().eq('message_id', ...)）
  FOREACH t IN ARRAY ARRAY['weight_records', 'meal_records', 'exercise_records'] LOOP
    PERFORM pg_temp.rw_expect_rows(format('i10 %s を message_id で DELETE', t),
      format('DELETE FROM public.%I WHERE message_id = %L', t, pg_temp.rw_id('MC2')), 1);
  END LOOP;
  -- 作り直し（commonData: client_id = 送信者・source = message・message_id・recorded_at = 送信時刻）
  PERFORM pg_temp.rw_expect_rows('i10 体重の INSERT（.select() = RETURNING）',
    format($sql$INSERT INTO public.weight_records (client_id, source, message_id, recorded_at, notes, weight)
                VALUES (%L, 'message', %L, %L, '64.0kg', 64.0) RETURNING *$sql$,
           pg_temp.rw_id('C'), pg_temp.rw_id('MC2'), v_at), 1);
  PERFORM pg_temp.rw_expect_rows('i10 食事の INSERT（AI の推定あり）',
    format($sql$INSERT INTO public.meal_records (client_id, source, message_id, recorded_at, notes, meal_type, images,
                                                 calories, protein_g, fat_g, carbs_g, ai_foods, estimated_by_ai, ai_source)
                VALUES (%L, 'message', %L, %L, 'カレー', 'dinner', ARRAY[]::text[],
                        700, 20, 25, 95, '[{"name":"カレー"}]', true, 'gemini')$sql$,
           pg_temp.rw_id('C'), pg_temp.rw_id('MC2'), v_at), 1);
  PERFORM pg_temp.rw_expect_rows('i10 運動の INSERT',
    format($sql$INSERT INTO public.exercise_records (client_id, source, message_id, recorded_at, memo, exercise_type,
                                                     duration, distance, calories, images)
                VALUES (%L, 'message', %L, %L, '3km', 'running', 20, 3, NULL, ARRAY[]::text[])$sql$,
           pg_temp.rw_id('C'), pg_temp.rw_id('MC2'), v_at), 1);
  PERFORM pg_temp.rw_as('postgres');

  FOREACH t IN ARRAY ARRAY['weight_records', 'meal_records', 'exercise_records'] LOOP
    EXECUTE format('SELECT count(*), min(to_jsonb(r)::text)::jsonb FROM public.%I r WHERE r.message_id = $1', t)
      INTO v_n, v USING pg_temp.rw_id('MC2');
    PERFORM pg_temp.rw_check(format('i10 %s の作り直した行（1 行・source = message・recorded_at = 40 日前の送信時刻）', t),
      v_n = 1 AND v->>'source' = 'message' AND v->>'client_id' = pg_temp.rw_id('C')::text
      AND (v->>'recorded_at')::timestamptz = v_at,
      format('%s 行 %s', v_n, coalesce(v::text, '(行が無い)')));
  END LOOP;
END $$;

\echo '--- case i11: postgres・service_role はガードの対象外であること（SAVEPOINT で戻す）'

DO $$ BEGIN PERFORM pg_temp.rw_as('postgres'); END $$;
SAVEPOINT i11;

DO $$
DECLARE
  v jsonb;
BEGIN
  PERFORM pg_temp.rw_as('postgres');
  PERFORM pg_temp.rw_expect_rows('i11 postgres が W_msg の直せない列を UPDATE',
    format($sql$UPDATE public.weight_records SET source = 'manual', message_id = NULL, created_at = '2020-02-02 00:00:00+00',
                       notes = 'i11' WHERE id = %L$sql$, pg_temp.rw_id('W_msg')), 1);
  PERFORM pg_temp.rw_expect_rows('i11 postgres が M_msg を DELETE',
    format('DELETE FROM public.meal_records WHERE id = %L', pg_temp.rw_id('M_msg')), 1);
  PERFORM pg_temp.rw_expect_rows('i11 postgres が created_at を送って INSERT（範囲の外の recorded_at・message_id 付き）',
    format($sql$INSERT INTO public.weight_records (id, client_id, weight, recorded_at, source, message_id, created_at, updated_at)
                VALUES (%L, %L, 66, '2020-03-03 00:00:00+00', 'message', %L, '2020-03-03 00:00:00+00', '2020-03-03 00:00:00+00')$sql$,
           pg_temp.rw_id('W_new'), pg_temp.rw_id('C'), pg_temp.rw_id('MC')), 1);
  v := pg_temp.rw_row('weight_records', pg_temp.rw_id('W_new'));
  PERFORM pg_temp.rw_check('i11 postgres の INSERT の created_at / updated_at は送った値のまま',
    (v->>'created_at')::timestamptz = '2020-03-03 00:00:00+00' AND (v->>'updated_at')::timestamptz = '2020-03-03 00:00:00+00',
    coalesce(v::text, '(行が無い)'));

  PERFORM pg_temp.rw_as('service_role');
  PERFORM pg_temp.rw_expect_rows('i11 service_role が X_msg の memo を UPDATE',
    format($sql$UPDATE public.exercise_records SET memo = 'i11' WHERE id = %L$sql$, pg_temp.rw_id('X_msg')), 1);
  PERFORM pg_temp.rw_expect_rows('i11 service_role が X_null を DELETE',
    format('DELETE FROM public.exercise_records WHERE id = %L', pg_temp.rw_id('X_null')), 1);
  PERFORM pg_temp.rw_as('postgres');
END $$;

ROLLBACK TO SAVEPOINT i11;

-- =============================================================================
-- [section:J] FK の参照動作（ガードは postgres = 参照側の表の所有者として動く参照動作を止めない）
-- =============================================================================
\echo '--- case j1: service_role が顧客を DELETE すると 3 表の行が CASCADE で消えること'

DO $$
DECLARE
  v_n bigint;
BEGIN
  PERFORM pg_temp.rw_as('service_role');
  PERFORM pg_temp.rw_expect_rows('j1 service_role が顧客 E を DELETE（delete-account）',
    format('DELETE FROM public.clients WHERE client_id = %L', pg_temp.rw_id('E')), 1);
  PERFORM pg_temp.rw_as('postgres');
  SELECT (SELECT count(*) FROM public.weight_records   WHERE client_id = pg_temp.rw_id('E'))
       + (SELECT count(*) FROM public.meal_records     WHERE client_id = pg_temp.rw_id('E'))
       + (SELECT count(*) FROM public.exercise_records WHERE client_id = pg_temp.rw_id('E'))
    INTO v_n;
  PERFORM pg_temp.rw_check('j1 E の記録（W_E・M_E・X_E）が CASCADE で消えた', v_n = 0, format('%s 行残っている', v_n));
END $$;

-- =============================================================================
-- [section:G] カタログ確認（postgres）
-- =============================================================================
\echo '--- case g1/g2: ガードトリガー 3 本とガード関数の定義が設計どおりであること'

DO $$ BEGIN PERFORM pg_temp.rw_as('postgres'); END $$;

DO $$
DECLARE
  e      record;
  r      record;
  v_fn   regprocedure := to_regprocedure('public.records_guard_write()');
  v_role text;
BEGIN
  IF v_fn IS NULL THEN
    RAISE EXCEPTION 'FAIL: g2 ガード関数 public.records_guard_write() が存在しない';
  END IF;

  FOR e IN
    SELECT * FROM (VALUES
      ('public.weight_records',   'weight_records_guard_write'),
      ('public.meal_records',     'meal_records_guard_write'),
      ('public.exercise_records', 'exercise_records_guard_write')
    ) AS v(tbl, tgname)
  LOOP
    SELECT t.tgenabled, t.tgtype::int AS tgtype, t.tgfoid,
           coalesce(array_length(t.tgattr::int2[], 1), 0) AS n_attr
      INTO r
      FROM pg_trigger t
     WHERE t.tgrelid = e.tbl::regclass
       AND t.tgname = e.tgname
       AND NOT t.tgisinternal;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'FAIL: g1 トリガー % が % に存在しない', e.tgname, e.tbl;
    END IF;
    IF r.tgenabled NOT IN ('O', 'A') THEN
      RAISE EXCEPTION 'FAIL: g1 トリガー % が無効 (tgenabled=%)', e.tgname, r.tgenabled;
    END IF;
    -- tgtype: 1 = ROW, 2 = BEFORE, 4 = INSERT, 8 = DELETE, 16 = UPDATE
    IF (r.tgtype & 1) = 0 OR (r.tgtype & 2) = 0 THEN
      RAISE EXCEPTION 'FAIL: g1 トリガー % が BEFORE ROW でない (tgtype=%)', e.tgname, r.tgtype;
    END IF;
    IF (r.tgtype & 4) = 0 OR (r.tgtype & 8) = 0 OR (r.tgtype & 16) = 0 THEN
      RAISE EXCEPTION 'FAIL: g1 トリガー % が INSERT / UPDATE / DELETE のすべてで発火しない (tgtype=%)', e.tgname, r.tgtype;
    END IF;
    IF r.n_attr <> 0 THEN
      RAISE EXCEPTION 'FAIL: g1 トリガー % に UPDATE OF の列指定がある（指定外の列が保護されない）', e.tgname;
    END IF;
    IF r.tgfoid IS DISTINCT FROM v_fn::oid THEN
      RAISE EXCEPTION 'FAIL: g1 トリガー % が % を呼ぶ（期待 %）', e.tgname, r.tgfoid::regprocedure, v_fn;
    END IF;
    RAISE NOTICE 'OK: g1 % on % → %（BEFORE ROW・INSERT/UPDATE/DELETE・列指定なし・有効）', e.tgname, e.tbl, v_fn;
  END LOOP;

  SELECT p.prosecdef, p.proconfig, p.proacl INTO r FROM pg_proc p WHERE p.oid = v_fn::oid;
  IF r.prosecdef THEN
    RAISE EXCEPTION 'FAIL: g2 ガード関数 % が SECURITY DEFINER（current_user が所有者になり判定不能）', v_fn;
  END IF;
  IF NOT coalesce('search_path=""' = ANY (r.proconfig), false) THEN
    RAISE EXCEPTION 'FAIL: g2 ガード関数 % に SET search_path = '''' が無い (proconfig=%)', v_fn, r.proconfig;
  END IF;
  -- proacl が NULL は既定権限 = PUBLIC に EXECUTE。grantee = 0 は PUBLIC
  IF r.proacl IS NULL OR EXISTS (SELECT 1 FROM aclexplode(r.proacl) a WHERE a.grantee = 0) THEN
    RAISE EXCEPTION 'FAIL: g2 ガード関数 % の EXECUTE が PUBLIC に付いている (proacl=%)', v_fn, r.proacl;
  END IF;
  FOREACH v_role IN ARRAY ARRAY['anon', 'authenticated', 'service_role'] LOOP
    IF has_function_privilege(v_role, v_fn::oid, 'EXECUTE') THEN
      RAISE EXCEPTION 'FAIL: g2 ガード関数 % の EXECUTE が % に残っている', v_fn, v_role;
    END IF;
  END LOOP;
  RAISE NOTICE 'OK: g2 % は SECURITY INVOKER・search_path=""・EXECUTE は所有者のみ', v_fn;
END $$;

\echo '--- case g3/g4: anon / authenticated / service_role の表の権限が設計どおりであること'

DO $$
DECLARE
  v_tbl  text;
  v_role text;
  v_priv text;
  v_bad  text[] := '{}';
BEGIN
  FOREACH v_tbl IN ARRAY ARRAY['public.weight_records', 'public.meal_records', 'public.exercise_records'] LOOP
    -- g3 anon: 書き込み権限なし（列単位を含む）・SELECT あり
    IF has_any_column_privilege('anon', v_tbl, 'INSERT') THEN
      v_bad := v_bad || format('anon INSERT on %s', v_tbl);
    END IF;
    IF has_any_column_privilege('anon', v_tbl, 'UPDATE') THEN
      v_bad := v_bad || format('anon UPDATE on %s', v_tbl);
    END IF;
    IF has_table_privilege('anon', v_tbl, 'DELETE') THEN
      v_bad := v_bad || format('anon DELETE on %s', v_tbl);
    END IF;
    IF NOT has_table_privilege('anon', v_tbl, 'SELECT') THEN
      v_bad := v_bad || format('anon の SELECT が無い on %s', v_tbl);
    END IF;
    -- g4 authenticated・service_role: 剥がしていない
    FOREACH v_role IN ARRAY ARRAY['authenticated', 'service_role'] LOOP
      FOREACH v_priv IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE'] LOOP
        IF NOT has_table_privilege(v_role, v_tbl, v_priv) THEN
          v_bad := v_bad || format('%s の %s が無い on %s', v_role, v_priv, v_tbl);
        END IF;
      END LOOP;
    END LOOP;
  END LOOP;

  IF cardinality(v_bad) > 0 THEN
    RAISE EXCEPTION 'FAIL: g3/g4 権限が設計と異なる: %', array_to_string(v_bad, ' / ');
  END IF;
  RAISE NOTICE 'OK: g3/g4 anon は書き込み権限なし・SELECT あり / authenticated・service_role は SELECT / INSERT / UPDATE / DELETE を維持';
END $$;

-- -----------------------------------------------------------------------------
-- ケース g5: 3 表の列が、このテストの「直せる列」「直せない列」「updated_at」のどれかであること
--   列が足されたら、顧客が直せる列かを決め、ガードの許可列（records_guard_write）と、このテストの
--   c1（直せない列）か i5（直せる列）と、下の一覧に足す
-- -----------------------------------------------------------------------------
\echo '--- case g5: 3 表の列がすべて、直せる列・直せない列・updated_at のどれかに決まっていること'

DO $$
DECLARE
  e          record;
  v_cols     text[];
  v_expected text[];
BEGIN
  FOR e IN
    SELECT * FROM (VALUES
      ('public.weight_records',
       ARRAY['weight', 'notes', 'recorded_at']),
      ('public.meal_records',
       ARRAY['meal_type', 'notes', 'images', 'calories', 'protein_g', 'fat_g', 'carbs_g',
             'estimated_by_ai', 'ai_foods', 'ai_source', 'recorded_at']),
      ('public.exercise_records',
       ARRAY['exercise_type', 'memo', 'images', 'duration', 'distance', 'calories', 'recorded_at'])
    ) AS v(tbl, allowed)
  LOOP
    SELECT array_agg(a.attname::text ORDER BY a.attname::text COLLATE "C") INTO v_cols
      FROM pg_attribute a
     WHERE a.attrelid = e.tbl::regclass AND a.attnum > 0 AND NOT a.attisdropped;
    SELECT array_agg(c ORDER BY c COLLATE "C") INTO v_expected
      FROM unnest(e.allowed || ARRAY['id', 'client_id', 'source', 'message_id', 'created_at', 'updated_at']) AS c;
    IF v_cols IS DISTINCT FROM v_expected THEN
      RAISE EXCEPTION 'FAIL: g5 % の列が %（このテストが決めている列 %）。足された列は、顧客が直せるかを決めてガードとテストに足す',
        e.tbl, v_cols, v_expected;
    END IF;
  END LOOP;
  RAISE NOTICE 'OK: g5 3 表の列はすべて、直せる列・直せない列（id / client_id / source / message_id / created_at）・updated_at のどれか';
END $$;

-- -----------------------------------------------------------------------------
-- ケース g6: authenticator（PostgREST の接続ロール）が SET ROLE できるロール
--   ガードは current_user が anon / authenticated 以外なら素通しにする（service_role と
--   FK の参照動作・migration を通すため）。authenticator の所属が増えると、
--   その新しいロールのリクエストはガードを素通りする（column_write_guards_test の g6 と同じ）
-- -----------------------------------------------------------------------------
\echo '--- case g6: authenticator の所属ロールがちょうど {anon, authenticated, service_role} であること'

DO $$
DECLARE
  v_expected text[] := ARRAY['anon', 'authenticated', 'service_role'];
  v_direct   text[];
  v_all      text[];
BEGIN
  IF to_regrole('authenticator') IS NULL THEN
    RAISE EXCEPTION 'FAIL: g6 ロール authenticator が存在しない';
  END IF;

  SELECT coalesce(array_agg(r.rolname::text ORDER BY r.rolname), '{}')
    INTO v_direct
    FROM pg_auth_members m
    JOIN pg_roles r ON r.oid = m.roleid
   WHERE m.member = to_regrole('authenticator');

  SELECT coalesce(array_agg(r.rolname::text ORDER BY r.rolname), '{}')
    INTO v_all
    FROM pg_roles r
   WHERE r.rolname <> 'authenticator'
     AND pg_has_role('authenticator', r.oid, 'MEMBER');

  IF v_direct IS DISTINCT FROM v_expected THEN
    RAISE EXCEPTION 'FAIL: g6 authenticator の直接の所属ロールが % （期待 %）', v_direct, v_expected;
  END IF;
  IF v_all IS DISTINCT FROM v_expected THEN
    RAISE EXCEPTION 'FAIL: g6 authenticator の推移的な所属ロールが % （期待 %）', v_all, v_expected;
  END IF;
  RAISE NOTICE 'OK: g6 authenticator の所属ロールは直接・推移とも %', v_direct;
END $$;

-- [section:END]
RESET ROLE;

ROLLBACK;

\echo ''
\echo 'ALL RECORDS WRITE GUARDS TESTS PASSED'
