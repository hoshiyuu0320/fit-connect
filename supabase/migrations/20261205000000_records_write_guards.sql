-- =============================================================================
-- Migration: records_write_guards
-- 目的（フェーズ5.14）: public.weight_records / public.meal_records / public.exercise_records に
--   書き込みのガードを入れる。行レベルの RLS（client_id = auth.uid() の自分の行か）はそのまま残し、
--   その上に「顧客（authenticated）が、どの行の、どの列に、どんな値を書けるか」を DB で決める層を足す。
--   5.8（20260922000200_column_write_guards.sql）・5.11（20261123000100_workout_assignment_write_guards.sql）
--   と同じく、顧客が書ける行・列・値を決める。sleep_records は対象外。
--
-- テスト: supabase/tests/records_write_guards_test.sql
--   （顧客の INSERT / UPDATE / DELETE の可否・anon・トリガー層だけの確認・正規経路の回帰・
--     FK の参照動作・カタログ確認。BEGIN...ROLLBACK で DB に何も残さない）
--
-- -----------------------------------------------------------------------------
-- 正規の書き込み経路（2026-12-05 grep 全数。パスはリポジトリルート相対）
-- -----------------------------------------------------------------------------
-- [Mobile]（ロール authenticated・顧客本人）
--   - ヘルスケア / Health Connect の体重の取り込み
--     fit-connect-mobile/lib/features/health/providers/health_sync_provider.dart（_syncWeight）が
--     fit-connect-mobile/lib/features/weight_records/data/weight_repository.dart を呼ぶ:
--       - createWeightRecordWithSource: INSERT {client_id, weight, notes, recorded_at, source: 'healthkit'}
--       - updateWeightRecord: UPDATE {weight, recorded_at}（取り込み済みの healthkit の行で値が違うとき）
--     読む範囲は「今 − 30 日」から「今 + 1 日」まで（startDate は health_sync_provider.dart、
--     終わりは fit-connect-mobile/lib/features/health/data/health_repository.dart の getWeightData）。
--     2026-04-26 の取り込み時点の版（ストアに残っている可能性がある）は INSERT だけで、
--     読み始めは前回の同期の時刻（初回は今 − 30 日）
--   - 各 repository の create / update / delete（今は画面から呼ばれていない。タスク 10.2 で
--     source = 'manual' の直接記録に使う）
--       weight_repository.dart / meal_repository.dart / exercise_repository.dart
--       - create: INSERT {client_id, 値の列, recorded_at, source: 'manual'}
--       - update: UPDATE {値の列, recorded_at}（渡した列だけ）
--       - delete: DELETE（id で 1 行）
-- [Edge Functions]（service_role）
--   - supabase/functions/parse-message-tags: 顧客が送ったタグ付きメッセージから INSERT
--     {client_id: メッセージの送信者, source: 'message', message_id: そのメッセージ, recorded_at: 送信時刻, ...}。
--     メッセージの編集では message_id ごとに DELETE して作り直す
--   - supabase/functions/delete-account: clients の DELETE → 3 表が ON DELETE CASCADE で消える
-- [Web] 3 表を読むだけ（fit-connect/src/lib/supabase/get*.ts）
-- [SQL] 3 表に書く関数は無い（set_updated_at の BEFORE UPDATE トリガーだけ。client_activity_snapshot・
--   異常検知・get_record_streak などは読むだけ）
--
-- -----------------------------------------------------------------------------
-- 顧客（authenticated）が書けるもの
-- -----------------------------------------------------------------------------
--   INSERT
--     - source: 食事・運動は 'manual' だけ。体重は 'manual' と 'healthkit'（ヘルスケアの取り込み）
--       → それ以外（'message'・NULL など）は RECORDS_SOURCE_FORBIDDEN
--     - message_id: NULL だけ（メッセージから記録を作るのは parse-message-tags）
--       → NULL でなければ RECORDS_MESSAGE_ID_FORBIDDEN
--     - recorded_at: 有限で、now() − 31 日 以上、上限 以下（省略すれば既定の now()）
--         上限: now() + 10 分。体重の source = 'healthkit'（ヘルスケアの取り込み）の行だけ now() + 1 日
--       → 外れたら RECORDS_RECORDED_AT_OUT_OF_RANGE
--         （31 日 = ヘルスケアの取り込みが読む 30 日分 + 余裕。10 分 = 端末の時計の小さなずれ。
--           1 日 = アプリがヘルスケアから読む範囲の終わり（今 + 1 日）と同じ。その日の記録に日付の終わりの
--           時刻（23:59 JST）を付けるアプリがあり、そのサンプルも当日の同期で入るようにする）
--     - created_at / updated_at: サーバーの時刻（now()）に置き換える（拒否しない）
--     - id（UUID）とそのほかの値の列: 顧客が決めてよい
--   UPDATE
--     - 直せる行: source が 'manual' の行（体重は 'healthkit' の行も）
--       → それ以外（'message'・NULL など）は RECORDS_UPDATE_FORBIDDEN
--     - 直せる列（これ以外の列が変わったら RECORDS_COLUMN_LOCKED）
--         体重: weight, notes, recorded_at
--         食事: meal_type, notes, images, calories, protein_g, fat_g, carbs_g,
--               estimated_by_ai, ai_foods, ai_source, recorded_at
--         運動: exercise_type, memo, images, duration, distance, calories, recorded_at
--       to_jsonb(NEW) − 許可列 と to_jsonb(OLD) − 許可列 を比べる（5.8 の messages_guard_update と同じ）ので、
--       id / client_id / source / message_id / created_at と、今後足される列は直せない
--     - recorded_at を変えるときは INSERT と同じ範囲（変えなければ範囲は見ない）。上限は行の source
--       （OLD.source）で決める: healthkit の体重の行は now() + 1 日、それ以外は now() + 10 分
--       （source は直せない列なので、通る UPDATE では NEW.source も同じ）
--     - updated_at は比べずに now() にする。BEFORE トリガーは名前の順に動き、set_updated_at は体重では
--       ガードより先、食事・運動ではガードより後に動くが、どちらの順でも now() になる
--   DELETE
--     - 消せる行: source が 'manual' の行だけ → それ以外は RECORDS_DELETE_FORBIDDEN
--   anon: 書けない（3 表の INSERT / UPDATE / DELETE の GRANT を剥がす + トリガーの ANON_WRITE_FORBIDDEN）。
--     SELECT の GRANT は残す（RLS で 0 行）
--   service_role と postgres（Edge Functions・FK の参照動作・SECURITY DEFINER 関数・migration）は制限しない
--   許可列の値そのもの（体重の値など）は、既存の CHECK 制約のまま
--
-- -----------------------------------------------------------------------------
-- 方式
-- -----------------------------------------------------------------------------
-- 1. ガード関数 public.records_guard_write()（3 表で共通。表ごとの source と許可列は関数の中で分ける）と、
--    表ごとの BEFORE INSERT OR UPDATE OR DELETE FOR EACH ROW のトリガー
--    （weight_records_guard_write / meal_records_guard_write / exercise_records_guard_write）。
--    - current_user が authenticated / anon のときだけ判定する。それ以外は素通し（INSERT・UPDATE は NEW、
--      DELETE は OLD を返す。BEFORE ROW トリガーが NULL を返すと、その行の操作が黙って取り消される）。
--      FK の参照動作（clients の削除の CASCADE）は参照側の表の所有者（postgres）として動くので止まらない
--    - current_user で見分け、auth.role() は使わない（lessons「トリガーで『誰が書いているか』は
--      current_user で見る」）。SECURITY INVOKER + SET search_path = '' + 完全修飾
--    - EXECUTE は PUBLIC / anon / authenticated / service_role から剥がす（トリガー関数は発火時に
--      EXECUTE を検査されない。lessons 5.10）
--    - UPDATE OF の列指定はしない（指定外の列・今後足される列の UPDATE で発火しなくなるため）
--    - BEFORE ROW トリガーは RLS の WITH CHECK より先に動く。他人の client_id での INSERT はガードの後に
--      RLS が拒否し、他人の行の UPDATE / DELETE は RLS で 0 行になる（どちらも今のまま）
-- 2. GRANT: 3 表の INSERT / UPDATE / DELETE を anon から剥がす。SELECT と、authenticated・service_role の
--    権限は変えない（顧客の書き込みの可否はトリガーが決める）
-- 3. 既存の行の整理（§5）: 元のメッセージの参照を、本人が送ったメッセージだけに揃える。message_id が、
--    その行の顧客本人が送ったメッセージ（messages.sender_id = client_id）を指していない行は、message_id を
--    NULL にする。parse-message-tags は client_id = メッセージの送信者で作る（リポジトリにある全版）ので、
--    その行は変わらない。整理する行では message_id だけを変え、updated_at は動かさない（set_updated_at を
--    その UPDATE の間だけ止めて戻す。weight の updated_at は client_activity_snapshot が同期の痕跡に使う）。
--    表ごとの件数を NOTICE（RECORDS_MESSAGE_ID_ALIGNED）に出す
-- 4. 末尾の検査（§6）: トリガー・関数・権限の最終形と §5 の結果を確かめ、違えば
--    RECORDS_GUARD_CHECK_FAILED で migration ごと中断する（REVOKE は自分が付与した権限しか剥がさない。
--    lessons「REVOKE は『自分が付与した権限』しか剥がさない」）
-- エラー: RAISE EXCEPTION '<固定コード>' USING ERRCODE = '42501'（insufficient_privilege → PostgREST は
--   authenticated に 403、anon に 401）。DETAIL に表・行・値、HINT に書ける範囲。
--   固定コード（メッセージ文字列。クライアント・テストはこの文字列で判定する。変更禁止）:
--     ANON_WRITE_FORBIDDEN / RECORDS_SOURCE_FORBIDDEN / RECORDS_MESSAGE_ID_FORBIDDEN /
--     RECORDS_RECORDED_AT_OUT_OF_RANGE / RECORDS_UPDATE_FORBIDDEN / RECORDS_COLUMN_LOCKED /
--     RECORDS_DELETE_FORBIDDEN / RECORDS_GUARD_UNKNOWN_TABLE（3 表以外の表に付けたとき）
--   末尾の検査: RECORDS_GUARD_CHECK_FAILED（P0001）
-- RLS ポリシーには触れない。
--
-- -----------------------------------------------------------------------------
-- 挙動の変化と互換性
-- -----------------------------------------------------------------------------
--   - ヘルスケアの体重の取り込み: INSERT（healthkit・message_id 無し・今 − 30 日〜今 + 1 日の recorded_at）と、
--     healthkit の行の UPDATE（weight / recorded_at）は通る。その日の記録に日付の終わりの時刻（23:59 JST）を
--     付けるアプリがあり（fit-connect-mobile/docs/tasks/lessons.md の 2026-04-18「バグ④」。
--     20260914000100_client_activity_snapshot.sql の COMMENT も「HealthKit の体重は計測日の 23:59 JST で
--     入る」としている）、アプリはそのサンプルを取りこぼさないよう「今 + 1 日」まで読む
--     （health_repository.dart の getWeightData）。healthkit の体重の上限をこれと同じ「今 + 1 日」にして
--     いるので、23:59 JST のサンプルも当日の同期で入る（今までどおり）。
--     古い版で前回の同期が 31 日より前なら、31 日より前のサンプルは入らない
--   - 体重の manual・食事・運動の recorded_at の上限は今 + 10 分（顧客が先の日時の記録を作ることはできない）
--   - recorded_at は UTC（toUtc().toIso8601String()。末尾が Z）で送ること。オフセットの無いローカル時刻を
--     送ると、DB はそれを UTC として読むので、日本時間の「今」は 9 時間先になり RECORDS_RECORDED_AT_OUT_OF_RANGE
--     になる（Mobile の体重・食事・運動の repository は 8.10 で UTC にそろえた）
--   - 顧客の INSERT の created_at / updated_at は、送っても now() になる
--   - anon は 3 表に書けなくなる（アプリは anon で書かない）
--   - parse-message-tags・delete-account（service_role）・Web（読むだけ）・読み取りと Realtime は変わらない
--
-- -----------------------------------------------------------------------------
-- 適用順・冪等性・適用後の確認
-- -----------------------------------------------------------------------------
--   - 本番の最新は 20261128000000（5.13。2026-11-28 適用）。本 migration はその後ろに並ぶので、
--     --include-all 無しで末尾に適用される。本番へ当てる前に `supabase migration list --linked` と
--     `supabase db push --dry-run` で、未適用がこの 1 本だけであることを確かめる
--   - 冪等: CREATE OR REPLACE FUNCTION / DROP TRIGGER IF EXISTS → CREATE TRIGGER / REVOKE /
--     §5 の UPDATE（2 回目は 0 行）/ 末尾の検査は読み取りのみ
--   - Supabase は各 migration をトランザクション内で流す（途中の失敗・§6 の検査の失敗は全体がロールバック）。
--     §5 はトリガーを作った後（3 表をロックした後）に流すので、適用中の書き込みと入れ違わない
--   - 適用前の確認（任意。§5 で message_id を NULL にする行の数。0 が期待値）:
--       SELECT 'weight_records' AS tbl, count(*) FROM public.weight_records r
--        WHERE r.message_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.messages m
--              WHERE m.id = r.message_id AND m.sender_id = r.client_id)
--       UNION ALL
--       SELECT 'meal_records', count(*) FROM public.meal_records r
--        WHERE r.message_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.messages m
--              WHERE m.id = r.message_id AND m.sender_id = r.client_id)
--       UNION ALL
--       SELECT 'exercise_records', count(*) FROM public.exercise_records r
--        WHERE r.message_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.messages m
--              WHERE m.id = r.message_id AND m.sender_id = r.client_id);
--   - 適用後の確認（SQL エディタ。すべて期待どおりなら 0 行）:
--       WITH t(tbl) AS (VALUES ('weight_records'), ('meal_records'), ('exercise_records'))
--       SELECT 'anon can write' AS problem, t.tbl AS target, p.priv AS detail
--         FROM t CROSS JOIN (VALUES ('INSERT'), ('UPDATE')) p(priv)
--        WHERE has_any_column_privilege('anon', 'public.' || t.tbl, p.priv)
--       UNION ALL
--       SELECT 'anon can write', t.tbl, 'DELETE'
--         FROM t WHERE has_table_privilege('anon', 'public.' || t.tbl, 'DELETE')
--       UNION ALL
--       SELECT 'guard trigger missing or disabled', t.tbl, t.tbl || '_guard_write'
--         FROM t
--        WHERE NOT EXISTS (SELECT 1 FROM pg_trigger g
--                           WHERE g.tgrelid = ('public.' || t.tbl)::regclass
--                             AND g.tgname = t.tbl || '_guard_write'
--                             AND g.tgenabled IN ('O', 'A')
--                             AND g.tgfoid = to_regprocedure('public.records_guard_write()'))
--       UNION ALL
--       SELECT 'guard function missing or executable', 'records_guard_write', r.rolname
--         FROM (VALUES ('anon'), ('authenticated'), ('service_role')) r(rolname)
--        WHERE coalesce(has_function_privilege(r.rolname, to_regprocedure('public.records_guard_write()'),
--                                              'EXECUTE'), true)
--       UNION ALL
--       SELECT 'message_id not sent by the client', 'weight_records', r.id::text FROM public.weight_records r
--        WHERE r.message_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.messages m
--              WHERE m.id = r.message_id AND m.sender_id = r.client_id)
--       UNION ALL
--       SELECT 'message_id not sent by the client', 'meal_records', r.id::text FROM public.meal_records r
--        WHERE r.message_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.messages m
--              WHERE m.id = r.message_id AND m.sender_id = r.client_id)
--       UNION ALL
--       SELECT 'message_id not sent by the client', 'exercise_records', r.id::text FROM public.exercise_records r
--        WHERE r.message_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.messages m
--              WHERE m.id = r.message_id AND m.sender_id = r.client_id);
--   - PostgREST の接続ロール authenticator の所属が、ちょうど anon / authenticated / service_role の
--     3 つであること（ガードは「anon / authenticated 以外」をすべて素通しにするので、PostgREST が
--     SET ROLE できるロールが増えると、そのロールの要求はガードを通らない）:
--       SELECT r.rolname FROM pg_auth_members m JOIN pg_roles r ON r.oid = m.roleid
--        WHERE m.member = 'authenticator'::regrole;
--   - あわせて、Mobile でヘルスケアの体重の取り込み（新しい日の追加・値の変わった日の更新。当日の分は
--     その日のうちに入る）ができること、タグ付きメッセージ（#体重 / #食事 / #運動）で記録が作られ、
--     メッセージの編集で作り直されることを確かめる
--   - 緊急時の戻し方（アプリの正規の書き込みが壊れたとき。原因に合わせて (1) から順に、小さい手当てで
--     済むものを選ぶ）:
--     (1) 正規の書き込みに要る列・値が足りない → records_guard_write の表ごとの source・許可列を直す
--         新しい migration を作る（§6 の検査とテストも同じに直す）
--     (2) トリガーが原因 → トリガーだけを止める（anon の GRANT の剥奪は残る）:
--           ALTER TABLE public.weight_records   DISABLE TRIGGER weight_records_guard_write;
--           ALTER TABLE public.meal_records     DISABLE TRIGGER meal_records_guard_write;
--           ALTER TABLE public.exercise_records DISABLE TRIGGER exercise_records_guard_write;
--         止めている間は、顧客が書ける行・列・値の判定が無くなる（RLS の行の判定は残る）。
--         直したら ENABLE TRIGGER で戻す
--     (3) 最後の手段: 全部戻す:
--           DROP TRIGGER weight_records_guard_write ON public.weight_records;
--           DROP TRIGGER meal_records_guard_write ON public.meal_records;
--           DROP TRIGGER exercise_records_guard_write ON public.exercise_records;
--           DROP FUNCTION public.records_guard_write();
--           GRANT INSERT, UPDATE, DELETE ON public.weight_records, public.meal_records,
--             public.exercise_records TO anon;
--         §5 で NULL にした message_id は戻さない（parse-message-tags が作った行は対象にならない）
-- =============================================================================


-- =============================================================================
-- 1. ガード関数 records_guard_write()（3 表で共通）
-- =============================================================================

CREATE OR REPLACE FUNCTION public.records_guard_write()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  -- 顧客が INSERT で指定できる source = 顧客が UPDATE できる行の source（表ごと）
  v_sources text[];
  -- 顧客が UPDATE で変えてよい列（表ごと）。updated_at は比べない（下で now() にする）。
  -- ヘッダー・§6 の検査・テストの許可リストと同じにしておくこと
  v_allowed text[];
  -- recorded_at の範囲（INSERT と、UPDATE で recorded_at を変えるとき）。上限は今 + 10 分で、
  -- 体重の source = 'healthkit' の行だけ今 + 1 日にする（下の INSERT / UPDATE で決める）
  v_min     timestamptz := now() - interval '31 days';
  v_max     timestamptz := now() + interval '10 minutes';
  v_new     jsonb;
  v_old     jsonb;
  v_columns text;
BEGIN
  -- service_role / postgres（FK の参照動作・SECURITY DEFINER 関数・migration）は対象外。
  -- DELETE は OLD を返す（NULL を返すと BEFORE ROW トリガーが削除を取り消してしまう）
  IF current_user NOT IN ('authenticated', 'anon') THEN
    IF TG_OP = 'DELETE' THEN
      RETURN OLD;
    END IF;
    RETURN NEW;
  END IF;

  -- anon は正規の書き手ではない（通常は GRANT の剥奪で権限の検査が先に落ちる）
  IF current_user = 'anon' THEN
    RAISE EXCEPTION 'ANON_WRITE_FORBIDDEN'
      USING ERRCODE = '42501',
            DETAIL  = format('table=%s.%s op=%s', TG_TABLE_SCHEMA, TG_TABLE_NAME, TG_OP),
            HINT    = format('anon ロールは %s に書き込めません。ログインしてから操作してください。', TG_TABLE_NAME);
  END IF;

  IF TG_TABLE_SCHEMA = 'public' AND TG_TABLE_NAME = 'weight_records' THEN
    v_sources := ARRAY['manual', 'healthkit'];
    v_allowed := ARRAY['weight', 'notes', 'recorded_at', 'updated_at'];
  ELSIF TG_TABLE_SCHEMA = 'public' AND TG_TABLE_NAME = 'meal_records' THEN
    v_sources := ARRAY['manual'];
    v_allowed := ARRAY['meal_type', 'notes', 'images', 'calories', 'protein_g', 'fat_g', 'carbs_g',
                       'estimated_by_ai', 'ai_foods', 'ai_source', 'recorded_at', 'updated_at'];
  ELSIF TG_TABLE_SCHEMA = 'public' AND TG_TABLE_NAME = 'exercise_records' THEN
    v_sources := ARRAY['manual'];
    v_allowed := ARRAY['exercise_type', 'memo', 'images', 'duration', 'distance', 'calories',
                       'recorded_at', 'updated_at'];
  ELSE
    -- 3 表以外に付けられたら、顧客の書き込みは通さない（fail closed）
    -- メッセージ文字列 'RECORDS_GUARD_UNKNOWN_TABLE' は固定。変更禁止。
    RAISE EXCEPTION 'RECORDS_GUARD_UNKNOWN_TABLE'
      USING ERRCODE = '42501',
            DETAIL  = format('table=%s.%s op=%s', TG_TABLE_SCHEMA, TG_TABLE_NAME, TG_OP),
            HINT    = 'records_guard_write は weight_records / meal_records / exercise_records 専用です。';
  END IF;

  -- ---------------------------------------------------------------------------
  -- INSERT: source・message_id・recorded_at を決め、created_at / updated_at はサーバーの時刻にする
  -- ---------------------------------------------------------------------------
  IF TG_OP = 'INSERT' THEN
    IF NOT coalesce(NEW.source = ANY (v_sources), false) THEN
      -- メッセージ文字列 'RECORDS_SOURCE_FORBIDDEN' は固定。変更禁止。
      RAISE EXCEPTION 'RECORDS_SOURCE_FORBIDDEN'
        USING ERRCODE = '42501',
              DETAIL  = format('table=%s source=%s allowed=%s', TG_TABLE_NAME,
                               coalesce(quote_literal(NEW.source), 'NULL'), array_to_string(v_sources, ',')),
              HINT    = '顧客が作る記録の source は manual です（体重はヘルスケアの取り込みの healthkit も可）。メッセージからの記録はサーバーが作ります。';
    END IF;

    IF NEW.message_id IS NOT NULL THEN
      -- メッセージ文字列 'RECORDS_MESSAGE_ID_FORBIDDEN' は固定。変更禁止。
      RAISE EXCEPTION 'RECORDS_MESSAGE_ID_FORBIDDEN'
        USING ERRCODE = '42501',
              DETAIL  = format('table=%s message_id=%s', TG_TABLE_NAME, NEW.message_id),
              HINT    = 'message_id はメッセージから記録を作るサーバーの処理だけが書きます。顧客が作る記録では指定しないでください。';
    END IF;

    -- ヘルスケアの取り込みの体重（NEW.source = 'healthkit'）だけ、上限を今 + 1 日にする。アプリが
    -- ヘルスケアから読む範囲の終わり（今 + 1 日）と同じで、日付の終わりの時刻を付けたサンプルも当日に入る
    IF TG_TABLE_NAME = 'weight_records' AND NEW.source = 'healthkit' THEN
      v_max := now() + interval '1 day';
    END IF;

    IF NOT coalesce(isfinite(NEW.recorded_at)
                    AND NEW.recorded_at >= v_min
                    AND NEW.recorded_at <= v_max, false) THEN
      -- メッセージ文字列 'RECORDS_RECORDED_AT_OUT_OF_RANGE' は固定。変更禁止。
      RAISE EXCEPTION 'RECORDS_RECORDED_AT_OUT_OF_RANGE'
        USING ERRCODE = '42501',
              DETAIL  = format('table=%s op=%s source=%s recorded_at=%s allowed=[%s, %s]', TG_TABLE_NAME, TG_OP,
                               NEW.source, coalesce(NEW.recorded_at::text, 'NULL'), v_min, v_max),
              HINT    = 'recorded_at は今から 31 日前から 10 分後までの日時にしてください（ヘルスケアから取り込む体重 = source が healthkit の体重は 1 日後まで）。';
    END IF;

    NEW.created_at := now();
    NEW.updated_at := now();
    RETURN NEW;
  END IF;

  -- ---------------------------------------------------------------------------
  -- UPDATE: 直せる行（OLD.source）→ 直せる列 → recorded_at の範囲（変えたときだけ）
  -- ---------------------------------------------------------------------------
  IF TG_OP = 'UPDATE' THEN
    IF NOT coalesce(OLD.source = ANY (v_sources), false) THEN
      -- メッセージ文字列 'RECORDS_UPDATE_FORBIDDEN' は固定。変更禁止。
      RAISE EXCEPTION 'RECORDS_UPDATE_FORBIDDEN'
        USING ERRCODE = '42501',
              DETAIL  = format('table=%s id=%s source=%s allowed=%s', TG_TABLE_NAME, OLD.id,
                               coalesce(quote_literal(OLD.source), 'NULL'), array_to_string(v_sources, ',')),
              HINT    = '顧客が直せるのは source が manual の記録だけです（体重は healthkit も可）。メッセージから作られた記録は、元のメッセージを編集すると作り直されます。';
    END IF;

    v_new := to_jsonb(NEW) - v_allowed;
    v_old := to_jsonb(OLD) - v_allowed;

    IF v_new IS DISTINCT FROM v_old THEN
      SELECT string_agg(coalesce(n.key, o.key), ', ' ORDER BY coalesce(n.key, o.key))
        INTO v_columns
        FROM jsonb_each(v_new) AS n
        FULL JOIN jsonb_each(v_old) AS o ON o.key = n.key
       WHERE n.value IS DISTINCT FROM o.value;

      -- メッセージ文字列 'RECORDS_COLUMN_LOCKED' は固定。変更禁止。
      RAISE EXCEPTION 'RECORDS_COLUMN_LOCKED'
        USING ERRCODE = '42501',
              DETAIL  = format('table=%s id=%s columns=%s', TG_TABLE_NAME, OLD.id, coalesce(v_columns, '(unknown)')),
              HINT    = format('顧客が直せる列は %s だけです。',
                               array_to_string(array_remove(v_allowed, 'updated_at'), ' / '));
    END IF;

    -- 上限は行の source（OLD.source）で決める。healthkit の体重の行だけ今 + 1 日（INSERT と同じ）。
    -- source は直せない列なので、ここまで来た UPDATE では NEW.source も同じ
    IF TG_TABLE_NAME = 'weight_records' AND OLD.source = 'healthkit' THEN
      v_max := now() + interval '1 day';
    END IF;

    IF NEW.recorded_at IS DISTINCT FROM OLD.recorded_at
       AND NOT coalesce(isfinite(NEW.recorded_at)
                        AND NEW.recorded_at >= v_min
                        AND NEW.recorded_at <= v_max, false) THEN
      RAISE EXCEPTION 'RECORDS_RECORDED_AT_OUT_OF_RANGE'
        USING ERRCODE = '42501',
              DETAIL  = format('table=%s op=%s id=%s source=%s recorded_at=%s allowed=[%s, %s]', TG_TABLE_NAME, TG_OP,
                               OLD.id, OLD.source, coalesce(NEW.recorded_at::text, 'NULL'), v_min, v_max),
              HINT    = 'recorded_at は今から 31 日前から 10 分後までの日時にしてください（ヘルスケアから取り込む体重 = source が healthkit の体重は 1 日後まで）。';
    END IF;

    NEW.updated_at := now();
    RETURN NEW;
  END IF;

  -- ---------------------------------------------------------------------------
  -- DELETE: source が manual の行だけ
  -- ---------------------------------------------------------------------------
  IF NOT coalesce(OLD.source = 'manual', false) THEN
    -- メッセージ文字列 'RECORDS_DELETE_FORBIDDEN' は固定。変更禁止。
    RAISE EXCEPTION 'RECORDS_DELETE_FORBIDDEN'
      USING ERRCODE = '42501',
            DETAIL  = format('table=%s id=%s source=%s', TG_TABLE_NAME, OLD.id,
                             coalesce(quote_literal(OLD.source), 'NULL')),
            HINT    = '顧客が消せるのは source が manual の記録だけです。';
  END IF;

  RETURN OLD;
END;
$$;

COMMENT ON FUNCTION public.records_guard_write() IS
  'weight_records / meal_records / exercise_records の BEFORE INSERT / UPDATE / DELETE ガード（current_user が authenticated / anon のときだけ）。'
  'anon は ANON_WRITE_FORBIDDEN。INSERT は source（食事・運動は manual、体重は manual / healthkit。違えば RECORDS_SOURCE_FORBIDDEN）・'
  'message_id が NULL（違えば RECORDS_MESSAGE_ID_FORBIDDEN）・recorded_at が有限で now() − 31 日〜now() + 10 分'
  '（体重の source = healthkit は now() + 1 日まで。アプリがヘルスケアから読む範囲の終わりと同じで、23:59 JST のサンプルも当日に入る。'
  '違えば RECORDS_RECORDED_AT_OUT_OF_RANGE）のときだけ通し、created_at / updated_at を now() にする。'
  'UPDATE は 行の source が同じ集合（違えば RECORDS_UPDATE_FORBIDDEN）・表ごとの許可列以外が不変（違えば RECORDS_COLUMN_LOCKED）・'
  'recorded_at を変えるなら同じ範囲（上限は行の source で決める） のときだけ通し、updated_at を now() にする。DELETE は source が manual の行だけ'
  '（違えば RECORDS_DELETE_FORBIDDEN）。いずれも 42501。service_role と postgres（FK の参照動作を含む）は素通し。'
  '仕様: 20261205000000_records_write_guards.sql ヘッダー';


-- =============================================================================
-- 2. ガード関数を RPC 面から外す
-- =============================================================================
-- トリガー関数は発火時に EXECUTE 権限を必要としない（検査は CREATE TRIGGER の時だけ）。
-- 関数を作ると PUBLIC に EXECUTE が付き、Supabase の既定権限で anon / authenticated /
-- service_role にも付くので、すべて剥がす（所有者 postgres だけが持つ）。

REVOKE ALL ON FUNCTION public.records_guard_write()
  FROM PUBLIC, anon, authenticated, service_role;


-- =============================================================================
-- 3. トリガー
-- =============================================================================
-- UPDATE OF <列> の列指定はしない（指定外の列・今後足される列の UPDATE で発火せず保護が抜けるため）。
-- 3 表の既存のトリガーは set_updated_at（BEFORE UPDATE）だけ（2026-12-05 repo）。

DROP TRIGGER IF EXISTS weight_records_guard_write ON public.weight_records;

CREATE TRIGGER weight_records_guard_write
  BEFORE INSERT OR UPDATE OR DELETE ON public.weight_records
  FOR EACH ROW
  EXECUTE FUNCTION public.records_guard_write();

DROP TRIGGER IF EXISTS meal_records_guard_write ON public.meal_records;

CREATE TRIGGER meal_records_guard_write
  BEFORE INSERT OR UPDATE OR DELETE ON public.meal_records
  FOR EACH ROW
  EXECUTE FUNCTION public.records_guard_write();

DROP TRIGGER IF EXISTS exercise_records_guard_write ON public.exercise_records;

CREATE TRIGGER exercise_records_guard_write
  BEFORE INSERT OR UPDATE OR DELETE ON public.exercise_records
  FOR EACH ROW
  EXECUTE FUNCTION public.records_guard_write();


-- =============================================================================
-- 4. 表の権限（anon の書き込みを剥がす）
-- =============================================================================
-- SELECT は残す（RLS で 0 行）。authenticated・service_role は変えない。

REVOKE INSERT, UPDATE, DELETE ON public.weight_records, public.meal_records, public.exercise_records
  FROM anon;


-- =============================================================================
-- 5. 既存の行の整理: 元のメッセージの参照を、本人が送ったメッセージだけに揃える
-- =============================================================================
-- message_id が、その行の顧客本人が送ったメッセージ（messages.sender_id = client_id）を指していない
-- 行は、message_id を NULL にする。parse-message-tags が作る行（client_id = メッセージの送信者）は
-- 変わらない。§3 でトリガーを作った後（3 表をロックした後）に流す。postgres で流れるのでガードは素通し。
-- 整理する行がある表では、set_updated_at を UPDATE の間だけ止めて updated_at を動かさない（変わるのは
-- message_id だけ）。weight の updated_at は client_activity_snapshot が同期の痕跡に使うため
-- （20260914000100_client_activity_snapshot.sql の COMMENT「weight / sleep を一括 UPDATE する migration を
-- 流すと…set_updated_at を一時的に無効にするか…」）。止める前の状態（O / A / R）に戻す。整理する行が
-- 無い表では何もしない（ALTER TABLE も流さない）。
-- メッセージ文字列 'RECORDS_MESSAGE_ID_ALIGNED' は固定。

DO $$
DECLARE
  v_tbl    text;
  v_state  "char";
  v_n      bigint;
  v_counts text[] := '{}';
  v_where  constant text :=
    'r.message_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.messages m '
    'WHERE m.id = r.message_id AND m.sender_id = r.client_id)';
BEGIN
  FOREACH v_tbl IN ARRAY ARRAY['weight_records', 'meal_records', 'exercise_records'] LOOP
    EXECUTE format('SELECT count(*) FROM public.%I r WHERE %s', v_tbl, v_where) INTO v_n;
    IF v_n > 0 THEN
      v_state := NULL;
      SELECT t.tgenabled INTO v_state
        FROM pg_catalog.pg_trigger t
       WHERE t.tgrelid = format('public.%I', v_tbl)::regclass
         AND t.tgname = 'set_updated_at'
         AND NOT t.tgisinternal;
      IF v_state IN ('O', 'A', 'R') THEN
        EXECUTE format('ALTER TABLE public.%I DISABLE TRIGGER set_updated_at', v_tbl);
      END IF;

      EXECUTE format('UPDATE public.%I r SET message_id = NULL WHERE %s', v_tbl, v_where);
      GET DIAGNOSTICS v_n = ROW_COUNT;

      IF v_state IN ('O', 'A', 'R') THEN
        EXECUTE format('ALTER TABLE public.%I ENABLE %s TRIGGER set_updated_at', v_tbl,
                       CASE v_state WHEN 'A' THEN 'ALWAYS' WHEN 'R' THEN 'REPLICA' ELSE '' END);
      END IF;
    END IF;
    v_counts := v_counts || format('%s=%s', v_tbl, v_n);
  END LOOP;

  RAISE NOTICE 'RECORDS_MESSAGE_ID_ALIGNED: %', array_to_string(v_counts, ' ');
END
$$;


-- =============================================================================
-- 6. トリガー・関数・権限の最終状態と §5 の結果の検査（満たさなければ migration 全体を中断）
-- =============================================================================
-- REVOKE は実行ロール自身が付与した権限しか外さない。別の grantor が付けた GRANT が残っていても
-- WARNING が出るだけでエラーにならない。リモートはオーナーの手動適用なので、剥奪が黙って
-- 空振りしたまま完了するのを防ぐ。検査内容（読み取りのみ。再実行しても同じ判定になる）:
--   (1) ガードトリガー 3 本が存在し、有効（tgenabled 'O' / 'A'）で、records_guard_write() を呼び、
--       BEFORE ROW・INSERT / UPDATE / DELETE で発火し、列指定が無い
--   (2) records_guard_write() が SECURITY INVOKER・search_path = '' で、EXECUTE を PUBLIC / anon /
--       authenticated / service_role のどれも持たない
--   (3) anon: 3 表の INSERT / UPDATE（列単位を含む）・DELETE が無い
--   (4) authenticated・service_role: 3 表の SELECT / INSERT / UPDATE / DELETE が残っている
--       （アプリと Edge Functions の書き込みを壊していない）
--   (5) message_id が、その行の顧客本人が送ったメッセージを指していない行が無い
-- PUBLIC への付与・ロールの継承による権限も has_*_privilege が拾う。
-- メッセージ文字列 'RECORDS_GUARD_CHECK_FAILED' は固定。変更禁止。

DO $$
DECLARE
  v_problems text[] := '{}';
  v_fn       constant regprocedure := 'public.records_guard_write()'::regprocedure;
  e          record;
  r          record;
  v_role     text;
  v_priv     text;
  v_n        bigint;
BEGIN
  -- (2) ガード関数
  SELECT p.prosecdef, p.proconfig, p.proacl
    INTO r
    FROM pg_catalog.pg_proc p
   WHERE p.oid = v_fn::oid;
  IF r.prosecdef THEN
    v_problems := v_problems || format('%s is SECURITY DEFINER', v_fn);
  END IF;
  IF NOT coalesce('search_path=""' = ANY (r.proconfig), false) THEN
    v_problems := v_problems || format('%s does not pin search_path to '''' (proconfig=%s)', v_fn, r.proconfig);
  END IF;
  IF r.proacl IS NULL
     OR EXISTS (SELECT 1 FROM pg_catalog.aclexplode(r.proacl) a WHERE a.grantee = 0) THEN
    v_problems := v_problems || format('PUBLIC has EXECUTE on %s (proacl=%s)', v_fn, r.proacl);
  END IF;
  FOREACH v_role IN ARRAY ARRAY['anon', 'authenticated', 'service_role'] LOOP
    IF has_function_privilege(v_role, v_fn::oid, 'EXECUTE') THEN
      v_problems := v_problems || format('%s has EXECUTE on %s', v_role, v_fn);
    END IF;
  END LOOP;

  FOR e IN
    SELECT * FROM (VALUES
      ('public.weight_records',   'weight_records_guard_write'),
      ('public.meal_records',     'meal_records_guard_write'),
      ('public.exercise_records', 'exercise_records_guard_write')
    ) AS v(tbl, tgname)
  LOOP
    -- (1) トリガー（tgtype: 1 = ROW, 2 = BEFORE, 4 = INSERT, 8 = DELETE, 16 = UPDATE）
    SELECT t.tgenabled, t.tgfoid, t.tgtype::int AS tgtype,
           coalesce(array_length(t.tgattr::int2[], 1), 0) AS n_attr
      INTO r
      FROM pg_catalog.pg_trigger t
     WHERE t.tgrelid = e.tbl::regclass
       AND t.tgname = e.tgname
       AND NOT t.tgisinternal;
    IF NOT FOUND THEN
      v_problems := v_problems || format('trigger %s on %s is missing', e.tgname, e.tbl);
    ELSE
      IF r.tgenabled NOT IN ('O', 'A') THEN
        v_problems := v_problems || format('trigger %s on %s is disabled (tgenabled=%s)',
                                           e.tgname, e.tbl, r.tgenabled);
      END IF;
      IF r.tgfoid IS DISTINCT FROM v_fn::oid THEN
        v_problems := v_problems || format('trigger %s on %s calls %s, expected %s',
                                           e.tgname, e.tbl, r.tgfoid::regprocedure, v_fn);
      END IF;
      IF (r.tgtype & (1 | 2 | 4 | 8 | 16)) <> (1 | 2 | 4 | 8 | 16) OR r.n_attr <> 0 THEN
        v_problems := v_problems || format('trigger %s on %s is not BEFORE ROW INSERT / UPDATE / DELETE without a column list (tgtype=%s, columns=%s)',
                                           e.tgname, e.tbl, r.tgtype, r.n_attr);
      END IF;
    END IF;

    -- (3) anon
    IF has_any_column_privilege('anon', e.tbl, 'INSERT') THEN
      v_problems := v_problems || format('anon has INSERT on %s (table or column level)', e.tbl);
    END IF;
    IF has_any_column_privilege('anon', e.tbl, 'UPDATE') THEN
      v_problems := v_problems || format('anon has UPDATE on %s (table or column level)', e.tbl);
    END IF;
    IF has_table_privilege('anon', e.tbl, 'DELETE') THEN
      v_problems := v_problems || format('anon has DELETE on %s', e.tbl);
    END IF;

    -- (4) authenticated・service_role（剥がしていないこと）
    FOREACH v_role IN ARRAY ARRAY['authenticated', 'service_role'] LOOP
      FOREACH v_priv IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE'] LOOP
        IF NOT has_table_privilege(v_role, e.tbl, v_priv) THEN
          v_problems := v_problems || format('%s lost %s on %s', v_role, v_priv, e.tbl);
        END IF;
      END LOOP;
    END LOOP;
  END LOOP;

  -- (5) §5 の結果（表の別名は PL/pgSQL の変数 r と重ならない名前にする）
  SELECT (SELECT count(*) FROM public.weight_records wr
           WHERE wr.message_id IS NOT NULL
             AND NOT EXISTS (SELECT 1 FROM public.messages m
                              WHERE m.id = wr.message_id AND m.sender_id = wr.client_id))
       + (SELECT count(*) FROM public.meal_records mr
           WHERE mr.message_id IS NOT NULL
             AND NOT EXISTS (SELECT 1 FROM public.messages m
                              WHERE m.id = mr.message_id AND m.sender_id = mr.client_id))
       + (SELECT count(*) FROM public.exercise_records er
           WHERE er.message_id IS NOT NULL
             AND NOT EXISTS (SELECT 1 FROM public.messages m
                              WHERE m.id = er.message_id AND m.sender_id = er.client_id))
    INTO v_n;
  IF v_n > 0 THEN
    v_problems := v_problems || format('%s rows still have a message_id that the client did not send', v_n);
  END IF;

  IF cardinality(v_problems) > 0 THEN
    RAISE EXCEPTION 'RECORDS_GUARD_CHECK_FAILED'
      USING ERRCODE = 'P0001',
            DETAIL  = array_to_string(v_problems, ' / '),
            HINT    = 'REVOKE が別の grantor の付与を外せていない可能性があります。pg_class.relacl / pg_attribute.attacl / pg_proc.proacl の grantor を確認し、その grantor で REVOKE してから再適用してください（migration 全体はロールバック済み）。';
  END IF;

  RAISE NOTICE 'RECORDS_GUARD_CHECK_OK: ガードトリガー 3 本・ガード関数・3 表の anon / authenticated / service_role の権限・message_id の整理を確認';
END
$$;
