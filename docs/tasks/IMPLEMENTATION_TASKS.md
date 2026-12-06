# FIT-CONNECT - 新機能タスク一覧

**作成日**: 2026年3月29日
**バージョン**: 2.0
**進捗状況**: フェーズ1 完了（追補 1.6 の Android の Health Connect 修正は 2026-11-23 にマージ。残りの、権限画面からプライバシーポリシーを開く導線は #125 で 2026-11-28 にマージ）/ フェーズ2 2.1〜2.5 完了（2.4 任意項目のみバックログ）/ フェーズ3・4 ほぼ完了 / フェーズ5・6 進行中（5.4 RLS の CI テスト基盤は #132 で 2026-11-28 にマージ（GitHub Actions で DB のテストを流す）。5.13 trainers を読める行と列を役ごとに絞る修正は #138 でマージし、2026-11-28 に本番へ適用（ログインしての確認もオーナーが済ませた）。5.14 記録の表（体重・食事・運動）の書き込みのガードは #143 で 2026-12-13 にマージ（本番へは 2026-12-06 に適用。適用後の確認はオーナー作業待ち）。5.3 の cron 失敗の監視は 2026-11-07 にリリース。11/16 に初めて失敗を知らせた。5.11 ワークアウトの割り当ての書き込みガードは #122 でマージし、2026-11-23 に本番適用済み。5.12 本番 Web（main）の API Route の認証は、main 向けの hotfix #124 で 2026-11-26 に本番へ出した（11/28 にオーナーがログインして確認し、問題なし））/ フェーズ7・8・9 完了（8.9 メッセージの送信の不具合〈失敗すると入力が消える・連打で二重に送られる〉の修正は #139 で 2026-12-05 にマージ。8.10 記録の日付の範囲が日本時間の 9:00 で区切られる不具合〈Mobile〉の修正は #140 で 2026-12-06 にマージ。8.11 運動のタブでワークアウトの完了が二重に数えられる不具合〈Mobile〉の修正は #141 で 2026-12-06 にマージ。8.12 Web の顧客詳細の運動タブでワークアウトの完了が二重に数えられる不具合の修正は #142 で 2026-12-06 にマージ。9.1 拡張③ 睡眠悪化はリモート適用済み。トレーナー向け push は PR1 Web Push の土台（#97）・PR2 朝のまとめ（#108）・メッセージ通知のクリックで会話を開く（#109）とも Supabase 側をリリース済みで、2026-10-18 に朝のまとめがオーナーの Chrome に届くことを確認。Web は develop の Preview で確認し、main へのリリースはオーナー作業待ち。他の拡張は未着手）/ フェーズ10 10.1 ローカル記録リマインダー マージ済み（#113、2026-11-14。アプリの更新はオーナー作業待ち）・10.3 記録ストリーク表示 マージ済み（#121、2026-11-23。DB の関数は本番適用済み。アプリの更新はオーナー作業待ち）・10.2 記録タブからの直接記録 マージ済み（#144、2026-12-13。アプリの更新はオーナー作業待ち）・10.4 オフライン Outbox の PR1（記録のシートの送信キュー）実装・QA 済み（2026-12-07、PR 前）
**最終更新**: 2026年12月7日 - フェーズ10.4 PR1: 記録のシートの送信キューを実装（ブランチ `feature/offline-outbox`。#144〈10.2〉の上に積んで作り、2026-12-13 に #144 のマージ後の develop へ載せ直した。設計 `docs/superpowers/specs/2026-12-06-offline-outbox-design.md`、計画 `docs/superpowers/plans/2026-12-06-offline-outbox-pr1.md`）。オーナー決定（2026-12-06）: 設計 §3 の D1〜D8 はすべて推奨（A）。記録のシート（体重・食事・運動の作成・編集・削除）の保存を、端末のキュー（アカウントごとの JSON。食事の写真は端末へコピーし、上げる先もそのときに決める）に通す。圏外・返事が無いときは 5 秒以内にシートを閉じて「送信待ち」にし、アプリが前面にある間に古い順に送り直す。二重を防ぐのは 10.2 と同じ（端末で決めた id・23505 の読み直し）で、2 回目からの作成は INSERT のあとに値を UPDATE し、1 回でも送った作成の削除は消し合わずに削除に置き換え、送る前と送ったあとにログイン中の uid を確かめる。記録のタブに送信待ちの件数と「今すぐ送る」・送れなかった件数・行のラベル・送れなかったときのダイアログ（「直して送る」「消す」）。リマインダー（10.1）は送信待ちの今日の作成を記録済みに数え、手動のログアウトでそのアカウントのキューを消す。DB・Edge Function の変更は無い。単体テスト 2425 → 3008 件。隔離スタック（kong を止めて圏外、一時停止して返事なし）に向けた iOS シミュレータ・Android エミュレータで QA。lessons に、送り直す作成は前の試行で届いていたかもしれないとして組み立てること・トークンの更新が拒まれると例外にならずに anon のキーで送られること・QA の計画の期待値は実装の途中で決めた判断と同じときに直すこと・iOS シミュレータの時刻のホイールの回し方とログの読み方を追加。5.14 を #143 のマージ（12/13）に合わせて更新。2026年12月6日 - フェーズ5.14: 記録の表（体重・食事・運動）に書き込みのガードを入れた（ブランチ `fix/records-write-guard`、migration `20261205000000_records_write_guards.sql`）。5.8・5.11 と同じく、顧客が書ける行・列・値を DB のトリガーで決める（足せるのは手入力〈体重はヘルスケアの取り込みも〉の行だけ、元のメッセージはサーバーだけが入れる、記録の日時は 31 日前から 10 分後まで〈ヘルスケアの体重は 1 日後まで〉、直せるのは手入力〈体重はヘルスケアも〉の行の値の列だけ、消せるのは手入力の行だけ）。10.2（記録タブからの直接記録）の土台。SQL のテスト（確認 253 件）と、隔離スタックでのアプリと同じ形の HTTP の要求 30 件で確認。2026-12-06 に本番へ適用（オーナーの指示で Claude が `supabase db push`。当てたあとに関数・トリガー・権限を読み取りで確認）。Mobile の CLAUDE.md の RLS の説明に記録の表を足した。10.2 を #144 のマージ（12/13）に合わせて更新。lessons に、日時の範囲のガードは書き込みの経路が付ける時刻（その日の 23:59 など）と時差の無い日時の文字列に合わせて決めること・既存の行を整える migration は当てる前に本番で対象の行を数えることを追加。2026年12月6日 - フェーズ10.2: 記録タブからの直接記録を実装（ブランチ `feature/quick-record`、設計 `docs/superpowers/specs/2026-11-29-quick-record-design.md`、計画 `docs/superpowers/plans/2026-12-06-quick-record.md`）。オーナー決定（2026-12-05）: 設計 §3 の D1〜D8 はすべて推奨（A）。Mobile の記録タブの体重・食事・運動の各タブに「〜を記録」を置き、ボトムシートから記録の表へ直接書く（`source = manual`。端末で決めた id・20 秒で時間切れ・失敗はシートの中に出して入力を残す）。「トレーナーにも送る」をオンにしたときだけ、今までどおりタグ付きのメッセージで送る。手入力の行だけ同じシートで編集・削除できる。リマインダー（10.1）の通知から、体重・朝食・昼食・夕食はそのシートを開く。DB の書き込みのガードは 5.14（#143、本番適用済み）。Web は体重のタブの最近の記録のメモの表示と、会話の記録ログが空のときの文言を直した。単体テスト 1925 → 2425 件。隔離スタックに向けた iOS シミュレータ・Android エミュレータ・内蔵ブラウザで QA し、iOS の数字のキーボードを閉じられない不具合を見つけて直した。8.12 を #142 のマージ（12/6）に合わせて更新。lessons に、ボトムシートの入力は外を押す・ドラッグでキーボードを閉じられるようにすること・通知から画面を開くときは上に残った画面と次の要求を見分けること・iOS シミュレータで通知から開く確認の手順を追加。2026年12月6日 - フェーズ8.12: Web の顧客詳細の運動タブでワークアウトの完了が二重に数えられる不具合を修正（ブランチ `fix/web-exercise-double`。8.11 の Web 版）。プランの完了（割り当て）と、完了報告からサーバーの関数（`parse-message-tags`）が作る運動の記録（その他）の両方が並び、運動数と消費カロリーも2回分になっていた。顧客詳細は運動の記録を読むときに元のメッセージのタグと本文も取り、完了報告から作られた記録（見分け方は Mobile と同じ）を、同じ日のプランがタブに読み込まれているときだけ除く（割り当ては直近30日しか読まないので、それより前の月とプランを消した日の完了は記録の1件として残す）。単体テスト 661 → 685 件。隔離スタックで、顧客の書き込みからサーバーの関数が記録を作る本物の経路を通し、内蔵ブラウザで確認（直す前のコードでは同じデータで二重になることも確認）。8.11 を #141 のマージ（12/6）に合わせて更新し、8.11 のフォローアップ候補（Web の顧客詳細の運動タブ）を 8.12 に結び付けた。lessons に、重複を除くときは両方の読み込む範囲をそろえて考えること・supabase-js の select に和の型の列の文字列を渡すと行の型を解析できないこと・Web の QA で顧客の書き込みは顧客のトークンで REST から書くことを追加。2026年12月5日 - フェーズ8.11: Mobile の運動のタブでワークアウトの完了が二重に数えられる不具合を修正（ブランチ `fix/exercise-tab-double`）。プランを完了すると、アプリが割り当てを完了にしたうえで `#運動:完了` の完了報告を送り、サーバーの関数（`parse-message-tags`）がそれを運動の記録（その他）にもするため、運動のタブで同じ1回が「プランの完了」と「その他」の2件になり、合計の回数と消費 kcal も2回分になっていた。運動の記録を読むときに元のメッセージのタグと本文も取り、完了報告から作られた記録は一覧・合計・カレンダーから除く。単体テスト 1885 → 1900 件。隔離スタックに向けた iOS シミュレータで、サーバーの関数が記録を作る本物の経路まで確認（直す前のコードでは同じデータで二重になることも確認）。Web の顧客詳細の運動タブにも同じ二重があるのをフォローアップ候補に書いた。8.10 を #140 のマージ（12/6）に合わせて更新。lessons に、1つの出来事が2か所に書かれると両方を並べる画面で二重になること・片方を除くときは元のメッセージ（タグと本文の先頭）で見分けることを追加。2026年12月5日 - フェーズ8.10: Mobile の記録の日付の範囲が日本時間の 9:00 で区切られる不具合を修正（ブランチ `fix/records-date-range`）。体重・食事・運動の repository が時差の無い文字列で範囲を送り、DB が UTC として読んでいたため、今日の食事とホームの食事の回数に 0:00〜8:59 の記録が入らず、今週・今月・カレンダーの境目も 9:00 になっていた。範囲と日時は UTC（末尾が `Z`）で送り、今日・今週の件数は半開区間にした。書き込み（食事・運動の作成・更新、`goal_set_at`、`edited_at`）も UTC にそろえた。単体テスト 1885 → 1910 件。隔離スタックに向けた iOS シミュレータで確認（直す前のコードでは同じデータでずれが出ることも確認）。8.9 を #139 のマージ（12/5）に合わせて更新。Mobile のタスク表の「別タスクの候補」1（2026-10-04）を 8.10 に結び付けた。lessons に、ローカルの `DateTime` の `toIso8601String()` には時差が付かず DB が UTC として読むこと・テストは送る値の末尾の `Z` と境目を確かめること・QA のデータは境目の前後に置くことを追加。2026年11月29日 - フェーズ8.9: Mobile のメッセージの送信の不具合を修正（ブランチ `fix/message-send-failure`）。送れなかったとき・時間切れのときは本文・写真・返信先を残し、知らせは入力行の上に出す（スナックバーは入力行と送信ボタンを覆っていた）。送信中は送信を受け付けず、連打しても1回だけ送る。送り直しは端末で決めた同じ id で送るので、届いていた送信は二重にならない。写真が1枚でも上がらなければ送らない。記録フォームを開いたときに入力欄のフォーカスだけが残る不整合も直した。単体テスト 1814 → 1885 件、SQL テストに1件（端末で決めた id の保存と重複）。隔離スタックに向けた iOS シミュレータで確認。5.13 を #138 のマージとオーナーのログインしての確認（11/28、問題なし）に合わせて更新。10.2 の方式をオーナーが決定（記録タブから直接記録。先に 8.9 を直す）。lessons に、失敗を握りつぶすと下書きが消えること・端末で決めた id で送り直しの重複を防ぐこと・送信中の印は送信の全体にかけること・失敗の知らせをスナックバーにしないこと・隔離スタックの kong と storage を止めて通信の失敗を作ることを追加。2026年11月28日 - フェーズ5.13（5.4 の作業で見つかった1点）: trainers を読める行と列を、役ごとに要る分だけにした（ブランチ `fix/rls-baseline-followup`、migration `20261128000000_trainers_select_scope.sql`。Web・Mobile のコードの変更は無い）。テスト `trainers_rls_test.sql` を足し、`rls_baseline_test.sql` の許可リストを直した（手元で 23 本すべて成功）。隔離スタックで、Web（develop・main）と Mobile（全部の版）の要求・GraphQL・Realtime を、当てる前と後で確かめた。2026-11-28 に本番へ適用（オーナーの指示で Claude が `supabase db push`。migration の最後の確認も本番で通った）。5.4 を #132 のマージ（11/28）に合わせて更新。lessons に、列単位の GRANT は `select *` を丸ごと落とすこと・権限を絞る migration は最後に結果を確かめて違えば止めること・Realtime と GraphQL も同じ権限に従うこと・Mobile の古い版の読み方を git の歴史から洗い出すことを追加。2026年11月28日 - Web のスケジュールの週・日表示で、曜日のヘッダーと下のグリッドの罫線がずれる不具合を修正（#128、ブランチ `fix/calendar-grid-alignment`。ヘッダーと終日の行が縦スクロールの外にあり、スクロールバーが常に出る環境ではその幅だけグリッドが狭くなっていた。ヘッダーと終日の行をスクロールの中に移して上に固定。隔離スタックで QA し、修正前の版で 15px のずれが再現することも確認。終日の行は画面では未確認）。lessons に、並行するセッションの QA で内蔵ブラウザの Cookie が上書きされることを追加。2026年11月28日 - フェーズ5.4 RLS の CI テスト基盤を実装（ブランチ `feature/rls-ci-tests`。オーナー決定: GitHub Actions で流す。全部の表について RLS・条件の無いポリシー・anon と他人のトレーナー / 顧客から見えない・書けないことを確かめる `supabase/tests/rls_baseline_test.sql`、全テストを流す `supabase/tests/run_all.sh`、README、`.github/workflows/supabase-db-tests.yml`。手元で 22 本すべて成功し、負の対照も確かめた。DB・アプリの変更は無い）。lessons に、UPDATE の穴を列を読まない形で試すこと・権限で止まる穴はポリシーの静的な確認でも守ること・psql の出力の順序・CI の `supabase db start` を追加。GitHub の上での最初の実行（この PR の CI）も成功（22 本）。プランのフォームの修正（5.12 のフォローアップ）を #129 のマージ（11/28）に合わせて更新。2026年11月28日 - 5.12 のフォローアップ: Web のプランの作成・編集のフォームで、空の数値欄があると保存できない不具合を修正（ブランチ `fix/plan-form-empty-number`。空欄は値なしとして保存し、編集で消した説明・推定時間・回数・重量は消える。数値欄のエラーと保存の失敗を画面に出す。単体テスト 20 件。隔離スタックでブラウザの QA。develop だけで、本番〈main〉には出ていない）。5.12 のログインしての確認をオーナーが済ませた（問題なし）。lessons に、react-hook-form の `valueAsNumber` が空欄を NaN にすることと、隔離スタックの Web の QA でテストログインのボタンを使う方法を追加。2026年11月28日 - フェーズ5.12 を完了に。main 向けの hotfix #124（ブランチ `fix/main-api-auth-hotfix`。develop の 5.5・5.9 の認証と所有検証を main の API Route 22 本に当て、使われていない2本を削除。本番でカルテの作成・編集が 500 になっていた不具合も直した）を 11/26 14:50 JST にオーナーがマージし、Vercel の本番デプロイ（`387ff69`）は 14:52 に成功。Claude がログインなしの要求で本番を確認（`GET /api/tickets/all` と `POST /api/messages/send` は 401、削除した2本は 404、トップと `/login` は 200）。残り: ログインしての確認（オーナー）・develop の新規登録（`trainers/create`）を hotfix の版にそろえる（develop を main へ出す前に。出すと7本が衝突する）・#124 の QA で見つかった小さな弱点3つ・プランのフォームで空の数値欄があると保存できない不具合（5.12 とは別）。lessons に、列を消す migration の前に本番の Web（main）がその列を使っていないか確かめること・本番に出たかを新旧で応答が変わる読み取りの要求で先に確かめること・main への hotfix は develop へ戻す作業を残すことを追加。1.6 の残りを #125 のマージ（11/28）に合わせて更新。2026年11月23日 - フェーズ1.6 の残り: Health Connect の権限画面の「プライバシーポリシー」から、アプリのプライバシーポリシーを開くようにした（ブランチ `fix/health-connect-privacy-policy`。Android だけ。新しい `PermissionsRationaleActivity` がブラウザで開いてすぐ閉じる。Android 13 以下の rationale の intent と 14 以上の activity-alias を、どちらもここへ向けた。エミュレータ〈Android 17〉で QA 済み）。あわせて、本番の Web（main）に規約の3ページが無く、アプリの規約・プライバシーポリシーのリンクが本番で 404 になることを確認（6.1）。2026年11月23日 - フェーズ5.11 を #122 でマージ（11/23）し、オーナーの依頼で Claude が本番へ適用（`supabase migration list --linked` と `supabase db push --dry-run` で未適用が `20261123000100` の1本だけであることを確かめてから `supabase db push`。権限・トリガー・関数・authenticator の所属・修正前の改ざんの跡〈0件〉を読み取りで確認。migration ヘッダーの確認のうち `information_schema` を使う部分は、MCP の読み取り専用ユーザーでは他のロールの権限が見えず素通りになるため、`has_column_privilege` などで確認）。5.12 はオーナー決定で、対応案 (A) の main 向けの修正を別のセッションで用意する（未開始）。2026年11月23日 - フェーズ5.11 ワークアウトの割り当ての書き込みガードを実装（ブランチ `fix/workout-assignment-write-guards`。migration `20261123000100` 1本 + SQL テスト。`workout_assignments` / `workout_assignment_exercises` の INSERT / UPDATE / DELETE を anon / authenticated から剥がし、顧客が書く列だけ列単位の UPDATE を戻す + 表ごとの BEFORE トリガーで「顧客本人・セルフガイドのプラン・許可列だけ」を強制。修正前は DB に直接届く経路（PostgREST に authenticated / anon で届く要求）で、顧客が `plan_id` / `trainer_id` などを書き換えられ、トレーナーが他トレーナーの顧客に割り当てを作れた。Web・Mobile は変更なし。リモート適用はオーナー作業待ち）。5.11 のレビューで、本番 Web（main、2026-04-26）の API Route 24 本のうち 20 本に 5.5 の認証が入っておらず、ログインなしで service_role を使うことが分かった（5.12。緊急・オーナー判断待ち）。10.3 を #121 のマージ（11/23）に合わせて更新。2026年11月23日 - フェーズ10.3 記録ストリーク表示を実装（ブランチ `feature/record-streak`、設計 `docs/superpowers/specs/2026-11-23-record-streak-design.md`。DB の関数 `get_record_streak`（migration `20261123000000`。オーナーの依頼で Claude が本番へ適用し、読み取りで確認）+ Mobile のホームの「今日のまとめ」の先頭に「記録の連続」の行。オーナー決定: 数えるのは自分で付けた記録だけ・出すのはホームだけ・1日抜けたら0から・バッジ（2-B）は今回入れない。Web は変更なし）。2026年11月23日 - マージと運用の記録を更新（Claude が GitHub と本番の読み取りで確認）。#113（10.1）・#119（8.6）を 11/14 に、#114（8.7 オフラインで起動するとログアウトされる不具合）・#116・#115・#118（8.8 ログに個人情報を出さない）・#117 を 11/23 にマージ（#115・#117・#118 は develop の上に載せ直してからマージ。#117 は #115 の上に積んでいたもの）。5.3 cron 失敗の監視は 11/7 にオーナーがリリースし、11/23 06:40 までの確認 32 回はすべて成功。11/16 03:00 の `auto-skip-workouts` の HTTP 503 を 06:40 に見つけて運営へ通知した（`sent=1/1`）。8.5 を #93（9/22 マージ）に合わせて完了に。2026年11月14日 - フェーズ8.6 Web のビルドが Google Fonts の応答次第で落ちる不具合を修正（next@15.5.12 の `next/font/google` に pnpm の patch で Next 16.4 の修正を当てる。ブランチ `fix/web-next-font-extensionless-url`）。2026年11月8日 - フェーズ1 追補 1.6: Android の Health Connect 連携が動いていなかった不具合を修正（ブランチ `fix/android-health-connect-activity`。`MainActivity` を `FlutterFragmentActivity` に、マニフェストの体重の権限を `READ_WEIGHT` に、README どおり `<queries>` と rationale の intent-filter を追加。睡眠は Android で `SLEEP_IN_BED` の代わりに `SLEEP_SESSION` を読み、拒否した権限を許可扱いにしないよう修正。プライバシーポリシーへの導線、0 時をまたぐ夜の分け方、Android での「HealthKit」表記は未対応）。2026年11月8日 - フェーズ10.1 ローカル記録リマインダーを実装（ブランチ `feature/local-record-reminder`、設計 `docs/superpowers/specs/2026-11-07-local-record-reminder-design.md`。Mobile だけ。5項目〈体重・朝食・昼食・夕食・運動〉のオン・オフと時刻、日本時間で7日分を端末に予約、記録済みの日は止める、押すとタグ入りのメッセージ画面 / プラン画面。iOS シミュレータと Android エミュレータで QA 済み。PR 前）。2026年11月1日 - フェーズ5.3 cron 失敗の監視（統合判断7-3）を実装（ブランチ `feature/cron-failure-monitor`、設計 `docs/superpowers/specs/2026-11-01-cron-failure-monitor-design.md`。migration `20261101000000` 1本（HTTP の4本の command を `request_id` を記録する形に書き換え・`cron_http_requests` / `cron_health_problems`・`run_cron_health_check`・cron `check-cron-health`（06:40 / 20:40 JST）を無効で登録）+ Edge Function `check-cron-health` 新設。問題があるときだけオーナーへ1通の Web Push。Web・Mobile は変更なし。リモート適用・deploy・secret の設定・cron の有効化はオーナー作業待ち。手順書 `2026-07-10-cron-vault-setup.md` §7）。2026年10月18日 - フェーズ9.1 拡張 push のリリースを記録（2026-10-12〜18。Claude が本番を読み取りで確認、またはオーナーが確認）。PR1（#97）: VAPID の鍵の作り直し（Edge Functions の secrets を 2026-10-04 18:17 JST に更新。DIGEST が漏えいした鍵と違うことを 10/12 に確認。Vercel に残っていた `VAPID_PRIVATE_KEY` は削除）・2関数の deploy（10/04 18:10 JST）・手順0（develop の Preview で `sent=1/1`、10/12）。Web は main へ出さず develop の Preview で確認する（オーナー決定 2026-10-12。Vercel の本番は main で、最後の本番デプロイは 2026-04-26。main へ出すと develop の 63 コミットが丸ごと出る）。PR2（#108）: migration `20261004000000` のリモート適用・`notify-trainer-alerts` の deploy（v1）・dry run・cron 有効化（いずれも 10/12。1人に絞った本送信は未対応のアラートが 0 件で飛ばした）→ 10/18 06:10 に初めての朝のまとめが `sent=1/1` でオーナーの Chrome に届き、「今日の対応」の「今朝」の目印も確認（成功条件の実機確認が完了）。#109（10/12 マージ）: parse-message-tags v28 を 10/12 23:44 JST に deploy（中身が #109 の版と一致。Preview での設計書 §6 の確認は未確認）。残り（オーナー）: Web の main へのリリース（課金画面を出す判断・Stripe の環境変数・Production の `NEXT_PUBLIC_VAPID_PUBLIC_KEY` の確認と一緒に）・9.2 の返信後の確認（Preview でできる）。2026年10月12日 - フェーズ9.1 拡張 push: メッセージ通知のクリックで、その顧客の会話を開く拡張を実装（ブランチ `feature/message-notification-open-chat`、設計 `docs/superpowers/specs/2026-10-12-message-notification-open-chat-design.md`。`parse-message-tags` が顧客→トレーナーの通知の data に `url: '/message?clientId=<顧客>'` を足し、メッセージ画面が `notification-clicked` の url で選び直す。書きかけがあれば切り替えず案内を出す（オーナー決定）。sw.js・DB・Mobile は変更なし。`parse-message-tags` の deploy はオーナー作業待ち）。PR2 朝のまとめは #108 でマージ（2026-10-12）。PR1 Web Push の土台を #97 でマージ（2026-10-04。リリースのオーナー作業は未確認）、PR2 朝のまとめを実装（ブランチ `feature/trainer-alert-push`。migration `20261004000000` 1本（通知種別 `client_alert` の CHECK + cron `notify-trainer-alerts` 06:10 JST）+ Edge Function `notify-trainer-alerts` 新設 + `push.ts`（種別・TTL・timeout）+ sw.js + 通知設定の種別「アラート（朝のまとめ）」+ 「今日の対応」の「今朝」の目印。cron は無効で登録。リモート適用・deploy・有効化はオーナー作業待ち。手順書 `2026-07-10-cron-vault-setup.md` §6）。本番の migration 一覧（読み取り）で 5.8（`20260922000200`）・5.10（`20260923000000`）の適用済みを確認（リモート最新は `20261003000000`）。10/10〜10/12 のマージ: #99（`.mcp.json` から Supabase のアクセストークンを削除し環境変数参照に）/ #100・#101（Mobile を Xcode 27 / Android の新環境でビルドできるように修正し、環境構築の手順を README に追記）/ #102（Web・Mobile の開発用テストログインボタン）/ #98（モバイル再デザイン。全タブ・詳細画面・共通部品）/ #104（セット完了の連続タップで古い状態が保存される不具合の修正）/ #105（Podfile.lock の追従）/ #103・#106（QA スキルを専用ツール + テストログインに整理し、Android エミュレータ用を追加）。2026年10月4日 - フェーズ9.1 拡張 トレーナー向け push を設計（`docs/superpowers/specs/2026-10-04-trainer-alert-push-design.md`。朝のまとめ1通・PR を2本に分割）し、PR1 Web Push の土台を実装（ブランチ `feature/web-push-foundation`。push.ts の宛先を user_type で絞る・設定画面を開いたときの購読の登録し直しと古い鍵の購読の解除・購読は最後に登録したトレーナー1人のもの。DB 変更なし）。Edge Functions の VAPID secrets をオーナーが登録（ただし旧手順書に載っていた鍵と同じだったため、作り直し待ち）。2026年10月3日 - フェーズ9.1 拡張③ 睡眠悪化アラート `sleep_decline` を実装（migration `20261003000000` 1本 + SQL テスト + Web の「今日の対応」表示と 9.3 の `sleep:7d` 引用への導線。Mobile 変更なし。ブランチ `feature/sleep-decline-alert`。リモート適用はオーナー作業待ち）。9.3 を #95 でマージし、Mobile で引用付きメッセージが平文のまま表示されることをオーナーが確認。2026年9月23日 - フェーズ9.3 MVP 実装（記録サイドパネルの「返信で触れる」＋顧客詳細の睡眠カード / 記録行からの「メッセージで触れる」→ メッセージ画面の引用チップ。Web のみ・DB / Mobile 変更なし。ブランチ `feature/record-reply-quote`）。9.2 を完了に更新（#91）。フェーズ5.10 実装（Advisor に残った search_path 未固定7本・anon 実行可能な SECURITY DEFINER 3本の是正: migration 1本 + テスト。追認不要をリモート dump の md5 で確認。リモート適用はオーナー作業待ち。ブランチ `fix/function-search-path-hardening`、#92）。2026年9月22日 - フェーズ9.1 PR1（#88）マージ・migration 3本リモート適用・本番 dry run と30日バックテスト（新規2件/30日）・初回手動実行・cron `detect-client-alerts` 有効化（オーナー）。9.2 PR2 に着手（ブランチ `feature/daily-triage`）。同日 フェーズ5.8 実装（clients / messages の列単位書き込みガード: clients は列レベル GRANT + 保護列トリガー、messages は INSERT / UPDATE ガードトリガー + テスト。リモート適用はオーナー作業待ち。ブランチ `fix/rls-column-write-guards`）。同日 フェーズ5.7 をオーナーがリモート適用・deploy し本番で確認（タグ付きメッセージで記録作成・pg_net 200）。同日 8.5 着手（顧客詳細の体重表示が最古の記録を最新として扱っていた不具合・アバター画像の読み込み失敗時の壊れた画像表示・レポートの終了日当日の記録漏れ。ブランチ `fix/client-detail-weight-order-avatar`）。同日 フェーズ5.7 実装（parse-message-tags の本番 URL 直書きと未認証の是正: トリガーは Vault の project_url / secret_key で送信先と apikey を決め、未登録なら送らない + 関数は apikey 照合と messages からの取り直し。ブランチ `fix/parse-message-tags-webhook`。migration の push → 関数 deploy はオーナー作業待ち）。同日 #86（8.4 cron の再試行 + sessions.memo の顧客非公開化）・#87（5.6 SECURITY DEFINER 関数の権限是正）をマージし、両方の migration をリモート適用（オーナー）。parse-message-tags を再デプロイ（push.ts の変更を反映）。2026年9月13日 - `send-session-reminders` cron をオーナーが有効化（#85 マージ）。cron 初回実行を確認（auto-skip は9件 skipped で正常 / cleanup-ai-images は RPC の一時的な 504 で失敗）→ 8.4 cron の再試行 + sessions.memo の顧客非公開化に着手（ブランチ `fix/cron-retry-session-memo`）。同日 フェーズ5.6 実装（SECURITY DEFINER 関数4本の権限是正: 追認 + 是正の migration 2本 + 権限テスト。リモート適用はオーナー作業待ち。ブランチ `fix/definer-function-privileges`）。2026年9月12日 - フェーズ8.3② 完了（セッション前日リマインダー: SQL 抽出関数 + Edge Function + cron（inactive 登録）+ Mobile 通知トグル。リモート適用済み・cron 有効化はオーナー判断）。同日ダークモード残件修正（#83）・cron 認証の secret キー移行（#84）。2026年9月10日 - フェーズ8.3① 完了（Mobile セッション表示 + セッション⇔カルテ連携 + トレーナー側の紐づけ導線。リモート適用済み・QA 完了）。各タスクの詳細設計は `docs/tasks/2026-07-08-solution-catalog.md`、共通基盤の設計決定は `docs/tasks/2026-07-10-integration-decisions.md` を参照

> **2026-04-26 モノレポ化完了**: 旧 `fit-connect-mobile` リポジトリを `git subtree` で取り込み、単一 git リポジトリで Web/Mobile 両方を管理する構成に移行。詳細は `docs/tasks/2026-04-26-monorepo-migration.md`。

---

## 目次

1. [フェーズ1: ヘルスケア連携（Mobile）](#フェーズ1-ヘルスケア連携mobile)
2. [フェーズ2: LLM（Claude）カロリー計算（Mobile + Supabase）](#フェーズ2-llmclaudeカロリー計算mobile--supabase)
3. [フェーズ3: オンボーディングフロー（Mobile）](#フェーズ3-オンボーディングフローmobile)
4. [フェーズ4: ランディングページ（Web）](#フェーズ4-ランディングページweb)
5. [フェーズ5: セキュリティ・基盤修復【緊急】](#フェーズ5-セキュリティ基盤修復緊急)
6. [フェーズ6: 収益化・リリース準備](#フェーズ6-収益化リリース準備)
7. [フェーズ7: 通知基盤統一](#フェーズ7-通知基盤統一)
8. [フェーズ8: 不具合修正・顧客体験の底上げ](#フェーズ8-不具合修正顧客体験の底上げ)
9. [フェーズ9: トレーナー介入機能](#フェーズ9-トレーナー介入機能)
10. [フェーズ10: リテンション機能](#フェーズ10-リテンション機能)
11. [バックログ（フェーズ11以降の候補）](#バックログフェーズ11以降の候補)

---

## 実装状況サマリー

| フェーズ | 機能 | 対象 | 進捗 | 状態 |
|---------|------|------|------|------|
| 1 | ヘルスケア連携（体重・睡眠） | Mobile + Web | 100% | 🟢 体重・睡眠連携・バックグラウンド同期・トレーナー可視化 完了 / 1.6（追補）Android の Health Connect 連携の修正（#115・#116・#117、2026/11/23 マージ。プライバシーポリシーへの導線は #125 で 2026/11/28 マージ） |
| 2 | LLM カロリー計算 | Mobile + Supabase | 90% | 🟢 2.1〜2.5 完了（スクショ取り込み含む）/ 2.4任意項目のみバックログ |
| 3 | オンボーディングフロー | Mobile | 90% | 🟡 3.1〜3.4 完了（cat2 3-A: 同意ダイアログ・通知権限プライミング・後段フロー・はじめの3ステップカード。2026/07/19、PR: feature/mobile-onboarding）/ コーチマーク・PageView式アプリ紹介の拡張のみ残 |
| 4 | ランディングページ | Web | 90% | 🟡 4.1〜4.4 + メタタグ・OGP + アナリティクス（GA4）完了（2026/07/12）/ Lighthouse最適化 残 |
| 5 | セキュリティ・基盤修復【緊急】 | Supabase + Web | 90% | 🟡 5.1・5.2・5.5 完了 / 5.3 cron migration 化済み・cron 認証を新 secret キー（apikey）方式へ移行（2026-09-12）・Vault 登録済み・2関数デプロイ + migration リモート適用済み・本番 dry run 200 確認済み / `auto-skip-workouts`・`cleanup-ai-images` とも有効化済み（2026-09-12）・`send-session-reminders` も有効化済み（2026-09-13）（手順書: `2026-07-10-cron-vault-setup.md`）・cron 失敗の監視 リリース済み（#112、2026-11-07。11/16 に auto-skip-workouts の HTTP 503 を検知して通知）/ 5.4 RLS の CI テスト基盤 完了（#132、2026-11-28。全部の表を確かめる共通のテスト + 全テストを流すスクリプト + GitHub Actions）/ 5.6 SECURITY DEFINER 関数の権限是正 完了（#87、リモート適用 2026-09-22）/ 5.7 parse-message-tags の本番 URL 直書き・未認証の是正 完了（#89、リモート適用・deploy・本番確認 2026-09-22） / 5.8 clients / messages の列単位書き込みガード 完了（#90、リモート適用済み。2026-10-12 に migration 一覧で確認） / 5.9 顧客編集 API の IDOR 修正（2026-09-22） / 5.10 残りの関数の search_path 固定・トリガー関数の EXECUTE 剥奪 完了（#92、リモート適用済み。2026-10-12 に migration 一覧で確認。適用後の確認（Security Advisor の再実行など）は未確認） / 5.11 ワークアウトの割り当ての列単位書き込みガード 完了（#122、リモート適用 2026-11-23。実際の利用での確認は未確認） / 5.12 本番 Web（main）の API Route の認証・所有検証 完了（hotfix #124、2026-11-26 マージ・本番デプロイ。ログインなしの要求が 401 になることを確認。ログインしての確認も 2026-11-28 にオーナーが済ませた（問題なし）。develop の新規登録をそろえる作業などのフォローアップが残り） / 5.13 trainers を読める行と列を役ごとに絞る 完了（#138、2026-11-28 に本番へ適用。ログインしての確認もオーナーが済ませた） / 5.14 記録の表（体重・食事・運動）の書き込みのガード 完了（#143、2026-12-06 に本番へ適用・2026-12-13 マージ。適用後の確認はオーナー待ち） |
| 6 | 収益化・リリース準備（Stripe/法務/アカウント削除/Apple Sign-In） | Web + Mobile + Supabase | 70% | 🟡 6.2 完了（アカウント削除 + Sign in with Apple）/ 6.1 完了（法務3ページ + user_consents + signup同意。Mobile側の顧客同意UIはフェーズ3の同意ダイアログとして実装済み 2026/07/19。ただし3ページは本番の Web〈main〉に未公開で、アプリのリンクは本番で 404。2026-11-23 確認）/ 6.3 Stripe課金コア実装済み（テスト・本番切替はオーナーのStripeセットアップ待ち。手順書: 2026-07-12-stripe-setup-guide.md）/ 6.4 完了（フェーズ4として実装済み）/ 6.5 支払記録 実装済み（領収書PDF・Stripe Connect は後回し） |
| 7 | 通知基盤統一（device_tokens + 共通ディスパッチャ） | Supabase + Web + Mobile | 100% | 🟢 7.1〜7.4 完了（7.4 通知権限プライミングはフェーズ3の 3.2 として実装。2026/07/19） |
| 8 | 不具合修正・顧客体験の底上げ | Mobile + Web + Supabase | 100% | 🟢 8.1 完了（2026/07/10）/ 8.2 Storage private化+署名URL+強制アップデート+orphan cleanup 完了（2026/08/30、リモート適用済み）/ 8.3 ①セッション表示 完了（2026/09/06）・②前日リマインダー 完了（2026/09/12、cron 有効化 2026/09/13）/ 8.4 cron 再試行 + sessions.memo 非公開化 完了（2026/09/22、#86）。残はオーナー作業（Firebase への APNs 認証キー登録・App Store 公開後の ios_store_url）と拡張のみ / 8.5 顧客詳細の体重表示（最新と最古の取り違え）・アバターの読み込み失敗時の表示 完了（#93、2026/09/22） / 8.6 Web のビルドが Google Fonts の応答次第で落ちる不具合 完了（#119、2026/11/14） / 8.7 オフラインで起動するとログアウトされる不具合 完了（#114、2026/11/23） / 8.8 ログに個人情報を出さない 完了（#118、2026/11/23） / 8.9 メッセージの送信の不具合 完了（#139、2026/12/05） / 8.10 記録の日付の範囲の9時間ずれ 完了（#140、2026/12/06） / 8.11 運動のタブの完了の二重 完了（#141、2026/12/06） / 8.12 Web の運動タブの完了の二重 完了（#142、2026/12/06） |
| 9 | トレーナー介入機能（異常検知・トリアージ） | Web + Supabase | 100% | 🟢 計画確定（2026/09/13、`2026-09-13-trainer-intervention-plan.md`）/ 9.1 MVP 完了（#88、2026/09/22 リモート適用・cron 有効化）/ 9.2 MVP 完了（#91、2026/09/22 マージ・migration `20260922200000` リモート適用済み）/ 9.3 MVP 完了（#95、2026/10/03 マージ）/ 9.1 拡張③ 睡眠悪化（#96、2026/10/03 リモート適用済み）/ 9.1 拡張 トレーナー向け push: PR1 Web Push の土台（#97、2026/10/04 マージ。鍵の作り直し・2関数の deploy 済み、手順0 は 2026/10/12 に develop の Preview で `sent=1/1`）・PR2 朝のまとめ（#108、2026/10/12 マージ・リモート適用・deploy・cron 有効化。2026/10/18 に初めての朝のまとめの到達を確認）・メッセージ通知のクリックで会話を開く（#109、2026/10/12 マージ・parse-message-tags v28 を deploy）。Web の main へのリリースはオーナー作業待ち（それまでブラウザ通知が届くのは Preview で購読したブラウザだけ）。拡張（カロリー超過の検知、閾値設定、消し込み、チャート点クリック、record_ref）は未着手 |
| 10 | リテンション機能（リマインダー・直接記録・ストリーク） | Mobile + Supabase | 85% | 🟡 10.1 ローカル記録リマインダー マージ済み（#113、2026-11-14。アプリの更新はオーナー作業待ち）/ 10.3 記録ストリーク表示 マージ済み（#121、2026/11/23。DB の関数は本番適用済み。アプリの更新はオーナー作業待ち）/ 10.2 記録タブからの直接記録 マージ済み（#144、2026/12/13。DB のガードは 5.14〈#143〉で本番適用済み。アプリの更新はオーナー作業待ち）/ 10.4 オフライン Outbox の PR1（記録のシートの送信キュー）実装・QA 済み（2026/12/07、PR 前）・PR2（チャット）未着手 |

> フェーズ5〜10 の出典: `docs/tasks/2026-07-08-solution-catalog.md`（施策詳細）/ `docs/tasks/2026-07-10-integration-decisions.md`（共通基盤の設計決定。**カタログと矛盾する場合はこちらが優先**）。「cat〇 △-△」はカタログ内の施策番号。

---

## フェーズ1: ヘルスケア連携（Mobile）

**目的**: Apple HealthKit / Google Health Connect から体重・睡眠データを取得し、アプリ内の記録と連携する

**概要**: 要件は実装着手時に詳細化する

### タスク

- [x] **1.1 HealthKit / Health Connect プラグイン導入**
  - [x] health パッケージ導入・権限設定
  - [x] iOS Info.plist / Android permissions 設定
  - [x] HealthRepository クラス作成（権限リクエスト・データ取得の抽象化）

- [x] **1.2 体重データ連携**
  - [x] HealthKit/Health Connect から体重データ読み取り（読み取りのみ）
  - [x] 既存の weight_records との同期ロジック（重複排除・メッセージ記録優先）
  - [x] 専用ヘルスケア連携設定画面（設定画面から遷移）
  - [x] アプリ起動時 + 手動同期ボタン
  - [x] 体重記録リストにソースアイコン表示

- [x] **1.3 睡眠データ連携** （2026-04-25 完了）
  - [x] HealthKit/Health Connect から睡眠データ読み取り（HealthRepository.getSleepData）
  - [x] 睡眠データモデル作成（sleep_records テーブル + RLS 5ポリシー、SleepRecord モデル + enums）
  - [x] 睡眠記録画面の作成（SleepRecordScreen: サマリー/週間/履歴）
  - [x] ホーム画面への睡眠サマリー表示（SleepSummaryCard: 3状態 + エラー時UX）
  - [x] 朝の目覚めダイアログ（4:00-12:00 JST、設定でON/OFF）
  - [x] 設定画面に睡眠トグル + 朝ダイアログトグル追加
  - 注: ローカル/リモートの Supabase に migration `20260422000000_create_sleep_records.sql` の適用が必要

- [x] **1.4 バックグラウンド同期** （2026-04-26 完了）
  - [x] バックグラウンドでの定期同期設定（フォアグラウンド時 `Timer.periodic` 1時間 + アプリ resume 時に lastSync が1時間超で再同期、`lib/app.dart`）
  - [x] 同期状態の表示（相対時間 + status アイコン + エラー詳細行、`HealthSettingsState` に `lastSyncStatus` `lastSyncError` 追加、SharedPreferences 永続化）
  - [x] エラー時のリトライ・通知（`_runWithRetry` 指数バックオフ最大3回 1s/2s、永続失敗時に `NotificationService.showSyncErrorNotification` 通知 ID=9001）
  - 注: `workmanager` は採用せず（iOS 制約と native 設定の複雑さを考慮）。フォアグラウンド/resume ベースで日常利用に十分な頻度を確保
  - 注: build_runner / flutter analyze はサンドボックスで未実行のため、ローカル環境で `dart run build_runner build --delete-conflicting-outputs` の実行を推奨

- [x] **1.5 睡眠データのトレーナー可視化（Web）** （2026-04-27 完了）
  - [x] Web側の型定義追加（`fit-connect/src/types/client.ts`: `SleepRecord`, `WAKEUP_RATING_OPTIONS`, `SLEEP_SOURCE_LABELS`）
  - [x] 担当トレーナーが閲覧可能になる RLS 調整 → 1.3 の `sleep_records_trainer_select` ポリシーで既に対応済（追加マイグレーション不要）
  - [x] クライアント詳細画面への睡眠サマリー・履歴表示
    - 新規タブ「睡眠」追加（page.tsx 統合 + lucide `Moon` アイコン）
    - `SleepChart`（Recharts ComposedChart, 推奨睡眠帯 7-9h ハイライト, 内訳ツールチップ）
    - `SleepTab`（期間フィルター 1W/1M/3M/ALL, 4種統計, 直近5件リスト, ソースバッジ）
    - `getSleepRecords`（直近180日, RLS委任）
  - [x] 睡眠データを踏まえたコメント/指導フローとの統合検討
    - `SummaryTab` に「睡眠（直近7日）」カード追加 — 平均睡眠時間・平均目覚め評価・記録日数
    - 平均6h未満 or 評価1.5以下で「改善余地あり」バッジ表示
    - メッセージ画面への明示的動線追加は次回タスクへ繰り延べ

- [ ] **1.6 （追補）Android の Health Connect 連携の不具合修正** （2026-11-08 着手、ブランチ `fix/android-health-connect-activity`。#115 を 2026-11-23 にマージ。残りのプライバシーポリシーへの導線は、ブランチ `fix/health-connect-privacy-policy` を #125 で 2026-11-28 にマージ）
  - Android では体重・睡眠とも Health Connect の権限画面が一度も開かず、連携できていなかった（1.1〜1.3 は iOS でのみ動作）
  - [x] `MainActivity` を `FlutterFragmentActivity` に変更（health プラグインが `ComponentActivity` の `registerForActivityResult` を使うため。`FlutterActivity` では起動時にプラグイン登録が `ClassCastException` で失敗していた）
  - [x] マニフェスト: 体重の権限を存在しない `READ_BODY_MEASUREMENTS` から `READ_WEIGHT` に。README どおり `<queries>`（`com.google.android.apps.healthdata` と rationale の intent）と MainActivity の `ACTION_SHOW_PERMISSIONS_RATIONALE` の intent-filter を追加
  - [x] エミュレータ（Android 17 / API 37、検証用ビルド）で確認: 起動時のエラーが消え、設定 › ヘルスケア連携のスイッチで権限画面が開く。許可で `READ_WEIGHT` が付き、手動同期で体重を読める。拒否でも案内が出て落ちない。タブ・戻る・ディープリンク（singleTop）・画像選択の結果も変更前と同じ
  - [x] Android の睡眠
    - `HealthRepository` が iOS 専用の `SLEEP_IN_BED` を要求・確認・取得に含めていたため、Android では要求全体が false になっていた
    - 影響していた箇所: 設定の睡眠スイッチ、オンボーディングの一括連携（体重も含めて失敗）、睡眠の同期
    - 型の一覧を OS ごとに分け、Android は `SLEEP_SESSION` を読むようにした
    - ステージの無いセッションは、セッションの長さを睡眠時間にする
  - [x] Android で睡眠を拒否しても許可扱いになっていた
    - 体重が許可済みだと、`requestAuthorization` が true を返していた
    - Android では `hasPermissions` で、全部許可されたかを確かめ直す
  - [x] エミュレータで睡眠を確認。Health Connect には、書き込み用の使い捨てアプリで3晩分を入れた
    - 睡眠のスイッチを入れると、権限画面に Sleep が出る
    - 拒否すると案内が出て、スイッチはオフのまま。許可すると `READ_SLEEP` が付く
    - 同期で3晩とも取り込まれ、記録 › 睡眠に次のように出る
      - 11/4: 3時間45分（ステージの合計）
      - 11/6: 6時間30分
      - 11/7: 7時間00分（ステージの無いセッション）
    - テスト用クライアントには、この3件の睡眠記録が残っている
  - [x] Health Connect の権限画面の「プライバシーポリシー」から開く先（activity-alias と rationale の intent）をプライバシーポリシーにする（2026-11-23、ブランチ `fix/health-connect-privacy-policy`。#125 を 2026-11-28 にマージ。アプリの更新はオーナー作業待ち。前はアプリが開くだけだった。Play の審査で求められうる）
    - 新しい `PermissionsRationaleActivity`（Kotlin。Flutter のエンジンは起動しない）が、`LegalLinks.privacyUrl` と同じ URL を外部のブラウザで開いてすぐ閉じる。ブラウザが無ければ Toast を出して閉じる
    - マニフェスト: Android 13 以下の `ACTION_SHOW_PERMISSIONS_RATIONALE` の intent-filter を MainActivity からこの画面へ移し、Android 14 以上の activity-alias `ViewPermissionUsageActivity` の向き先もこの画面にした（Android の公式の例と同じ形）
    - テスト `test/features/consent/health_connect_privacy_policy_test.dart`（URL が `LegalLinks.privacyUrl` と同じ・rationale を受けるのはこの画面だけ・alias の向き先と権限・exported）。実装の前に落ち、わざと壊すとそれぞれ狙った1件だけ落ちることを確認
    - エミュレータ（Android 17 / API 37、検証用ビルド）で確認: Health Connect の権限の要求の画面の「privacy policy」と、Health Connect の設定のアプリの画面の「Read privacy policy」から、alias → この画面 → Chrome に `https://fit-connect-xi.vercel.app/...` が渡る（ActivityTaskManager の記録）。この画面は残らず、最近使ったアプリにも出ない。戻ると権限の画面に戻り、拒否すると今までどおり案内が出る。Android 13 以下の入り口は adb の名指しの起動で同じ動きを確認（13 の端末では未確認）。アプリの起動・テストログイン・ディープリンクの受け手・5つのタブも変わらない
    - 未確認: ブラウザが無いときの Toast（コードを読んだだけ）。開いた先のページの中身（本番で 404。下の注意）
    - 注意: リンク先の `https://fit-connect-xi.vercel.app/privacy` は本番で 404（規約の3ページは develop にしか無い → 6.1）。ページが公開されるまで、Health Connect の画面からも、アプリの設定・同意ダイアログからも、プライバシーポリシーは読めない
  - [ ] （フォローアップ候補）Android のアプリ名が `fit_connect_mobile` のまま（マニフェストの `android:label`）。Health Connect の権限画面（「Allow fit_connect_mobile to access your fitness and wellness data?」）とホーム画面に出る。iOS の表示名は「Pocket Buddy」に変更済み（2026-12-12、ブランチ `chore/pocketbuddy-display-name-iphone-only`。あわせて iOS を iPhone 専用に: `TARGETED_DEVICE_FAMILY = 1`、`UISupportedInterfaceOrientations~ipad` を削除）。Android の表示名はオーナーが決める
  - [x] 睡眠を起床日でまとめるとき、0 時（JST）より前に終わるステージが前日に入っていた（2026-11-14 修正、ブランチ `fix/sleep-night-grouping`。#117 を 2026-11-23 にマージ）
    - iOS も同じ。既存の不具合
    - `getSleepData` を、点をひと晩ずつまとめてから（隙間が 3 時間未満なら同じ晩）、その晩の起床の JST 日付で分けるようにした
    - 同じ起床日に晩が複数あれば、合計が最も長い晩を1件にする（昼寝は足さない）
    - 取得は startDate の 2 日前から読み、起床が startDate の JST 日付より前の晩は返さない
      - iOS は開始時刻で絞って読む。そのため、同期の範囲の始まりが夜の途中だと、その夜の前半が抜けていた
    - すでに入った誤った行は消さない（オーナー決定）
      - 直したあとの同期で、直近 30 日のうち晩がある日は上書きされる
      - 晩の無い日にできた短い記録と、30 日より前の行は残る
    - テストを 11 件追加した。変更前の実装では、そのうち 9 件が失敗する
      - 0 時をまたぐ夜（前日の記録あり・なし）
      - Android のセッション
      - 昼寝
      - 寝ている途中の同期
      - 隙間 3 時間の境目
      - 取得範囲の境目
      - 前日がセッションだけの日
      - 同じ長さの晩
    - エミュレータ（Android 17 / API 37、検証用ビルド）で確認した
      - Health Connect に次の3件を入れて同期した: 11/7 23:00→11/8 06:30 と 11/9 23:00→11/10 07:00（どちらも最初のステージが 0 時前に終わる）、11/10 の昼寝
      - 11/8 は 7時間30分、11/10 は 8時間00分になった（昼寝は足されない）
      - 11/9 には記録ができない
      - 前日 11/7（ステージの無いセッション）は 7時間00分のまま。変更前の実装では、同じ形のデータで 40 分になる（テストで確認）
      - 手動で同期し直しても、起動し直しても同じ。タブと戻るの動きも変わらない
    - iOS シミュレータでは確かめていない。まとめ方は OS 共通のコードで、iOS 固有の点（IN_BED、ステージだけの夜）はテストで確かめた
    - テスト用クライアントには、11/8 と 11/10 の睡眠記録も残っている（Health Connect からは消した）
  - [x] Android でも「HealthKit」と表示される（#116 で修正、2026-11-23 マージ。Android は「Health Connect」、iOS は「HealthKit」のまま）
    - 箇所: ホーム、記録 › 睡眠の平均・7日間のグラフ・同期エラー
    - OS に合わせて「Health Connect」にする

---

## フェーズ2: LLM（Claude）カロリー計算（Mobile + Supabase）

**目的**: 食事の写真・テキスト入力、および他社食事アプリ（あすけん等）の画面スクリーンショットから、Claude API を使ってカロリー・栄養素を自動推定／取り込みする

**概要**: 要件は実装着手時に詳細化する

### タスク

- [x] **2.1 Claude API 連携基盤（Supabase Edge Function）**（2026-05-03 完了）
  - [x] Edge Function `estimate-meal-nutrition` 作成（Haiku 4.5 + prompt caching）
  - [x] プロンプト設計（食事内容 → 食品リスト + カロリー + PFC 推定）
  - [x] レスポンスのパース・バリデーション（コードフェンス除去 + totals 再計算）
  - [x] API キー管理（Supabase Secrets `ANTHROPIC_API_KEY`）
  - [x] Rate limit (`ai_estimation_logs` テーブル: 50/client/day, 1000/trainer/day)
  - [x] Subscription gate（`trainers.subscription_plan = 'pro'` のクライアントのみ）

- [x] **2.2 テキスト入力からのカロリー推定**（2026-05-03 完了）
  - [x] `MealTagForm` を 3-state ステートマシン化（input → loading → confirm）
  - [x] 推定結果の表示 UI（食品リスト + 編集可能な合計 kcal/P/F/C）
  - [x] 推定結果の確認・修正フロー（送信前にトレーナーへ送るデータをクライアントが調整可能）
  - [x] meal_records への保存統合（`messages.metadata` 経由 + `parse-message-tags` webhook 改修）
  - [x] `aiFeaturesEnabledProvider` で課金ゲート（free プランは AI を呼ばず既存挙動）
  - [x] エラー時フォールバック（snackbar + 「AIなしで送信」アクション）

- [x] **2.3 画像からのカロリー推定**（2026-05-09 完了 / QA: 2026-05-16）
  - [x] 食事写真撮影/選択 → Edge Function → Claude Vision → 結果表示
  - [x] 画像のアップロード・前処理（既存 image_picker quality 80 / max 1920x1080 で対応）
  - [x] 複数料理の認識・個別推定（最大3枚を1リクエストにまとめて claude-sonnet-4-6 へ）
  - [x] 推定結果の確認・修正フロー（PFC 編集可、画像は確認シートで読み取り専用ロック）
  - 注: image_urls の有無で claude-sonnet-4-6（画像）/ claude-haiku-4-5（テキスト）を動的切替。EMPTY_RESULT(422) エラーコード新設で「食事を識別できなかった」UI 分岐を実現
  - 注: 「挿入」時に message-photos/${userId}/ai/ へ upload、File↔URL Map で「戻る」再試行時の再 upload を防止。orphan cleanup ジョブは未実装（パス分離済み、将来課題）
  - 注: QA で発見した「推定中ネットワーク断→無限ロード」を client timeout（estimate 45s / upload 30s）追加で修正済み

- [x] **2.4 既存フローとの統合**（2026-05-31 (a) 完了 / 任意項目はバックログ）
  - [x] 「AI推定」ボタンの明示化（食事記録画面は閲覧専用のまま維持する方針に決定。AI推定をメッセージ #食事 タグフォーム内の明示ボタンへ分離）
    - 入力ステートの「挿入」1ボタンを、Pro クライアントでは「**AI推定**」（主・FilledButton・sparklesアイコン）＋「**AIなしで挿入**」（副・OutlinedButton）の2ボタンへ。free クライアントは従来どおり「挿入」1つ
    - **挿入経路から暗黙のAI推定を完全撤去**し、「挿入＝テキスト挿入」「AI推定＝推定」と責務分離（`_handleInsert` を `_handleInsert`(テキストのみ) と `_handleEstimate`(AI専用) に分割）
    - フラッシュ対策: `aiFeaturesEnabledProvider` 未解決時は保守的に free 版を表示（lessons.md「AsyncValueゲート」原則踏襲）
    - Pro 2ボタン版の `@Preview` 追加（`previewMealTagFormPro`, provider override）
    - 対象: `lib/features/messages/presentation/widgets/structured_tag_form.dart`（1ファイル）
  - 注: 食事記録画面への直接入力UI新設は見送り（プロダクトモデル「食事記録はメッセージ経由のみ」を維持）
  - [ ] メッセージタグ（#食事）からの自動推定（任意）→ **バックログ**（現状すでに明示AI推定で対応。手入力 #食事 送信の自動推定は将来課題）
  - [ ] 推定履歴・精度フィードバック機能（任意）→ **バックログ**（スキーマ・モデル・UIをゼロ新設要、規模大）

- [x] **2.5 食事アプリスクショ画像分析**（2026-05-31 完了）
  - [x] スクショ判定・抽出用プロンプト設計 → Edge Function に `input_kind='screenshot'` 分岐＋専用 `SCREENSHOT_SYSTEM_PROMPT`（「画面の数値を読み取る／推定しない」「app_name 自動検出」）
  - [x] Edge Function 拡張（2.1 を再利用、`input_kind='screenshot'` 分岐。claude-sonnet-4-6 画像ルート流用）
  - [x] 抽出フィールド: カロリー・PFC・食品名リスト・app_name（v1スコープ＝1食分の合計のみ。食事区分はフォーム選択を維持）
  - [x] 抽出結果の確認・修正フロー（2.3 の `MealEstimationConfirmView` を流用＋「<app名> から読み取り」ラベル）
  - [x] meal_records への保存統合（新カラム `ai_source` に `screenshot:<app名>` を記録。`text`/`photo` 経路も保存）
  - [x] 失敗時のフォールバック（`EMPTY_RESULT(422)` → 料理写真/テキスト入力へ誘導）
  - 入口: 食事タグフォーム上部にセグメント切替「料理を記録 / 他アプリから取込」（**Pro のみ**表示。free は従来フォーム）
  - 設計: `docs/superpowers/specs/2026-05-31-meal-screenshot-import-design.md` / 計画: `docs/superpowers/plans/2026-05-31-meal-screenshot-import.md`
  - 注: リモート反映（migration 適用 + Edge Function 2件デプロイ）は QA 後にユーザー確認のうえ実施
  - **バックログ（v1スコープ外）**: 1日サマリーからの複数記録一括生成 / スクショからの日付・食事区分自動読み取り（過去日付記録）
  - 補足: 他アプリユーザーの流入導線として位置付け（`docs/tasks/2026-04-29-feature-backlog.md` 1. AI機能より昇格）

---

## フェーズ3: オンボーディングフロー（Mobile）

**目的**: 新規ユーザーがアプリの使い方を理解し、初期設定をスムーズに完了できるフローを実装する

**詳細設計**: カタログ cat2 3-A（+ 3-B はじめの3ステップカード）

### タスク

- [x] **3.1 同意ダイアログ**（cat3 4-A の Mobile 側 = 6.1 残タスクの解消）
  - [x] terms / privacy / ai_processing の3 document をバージョン付きで `user_consents` に記録
  - [x] 初回サインイン後に表示・規約改定時は再同意を要求
  - 注: `ai_processing` は migration `20260719020000_onboarding_and_ai_consent.sql` で `user_consents.document` の CHECK を拡張して追加（健康データの AI 送信への顧客本人の明示同意。横断レビュー1-6節対応）

- [x] **3.2 通知権限プライミング**（= 7.4）
  - [x] 起動時の即時 requestPermission を廃止し、価値説明画面経由の権限リクエストに変更

- [x] **3.3 オンボーディング後段フロー**
  - [x] ヘルスケア連携提案（フェーズ1と連動）
  - [x] ~~夕食リマインダー提案（21:00）~~ → 2026-08-10 オーナー判断で削除（夕食のみ特別扱いする根拠が薄いため。フェーズ10で時刻・記録種類を選べる汎用記録リマインダーとして再検討）
  - [x] 完了状態の DB 管理: `clients.onboarding_completed_at`（migration `20260719020000`。Mobile が本人 RLS（clients_update_own）で自行 UPDATE。NULL = 未完了。既存ユーザーは NULL のまま）

- [x] **3.4 はじめの3ステップカード**（cat2 3-B）
  - [x] ホーム最上部に表示・達成状態はデータから導出・14日で消滅

- [ ] **3.5 拡張（任意・バックログ）**
  - [ ] コーチマーク（主要画面での初回表示ツールチップ）
  - [ ] PageView ベースのスワイプ式アプリ紹介（インジケーター・スキップ・次へボタン）

---

## フェーズ4: ランディングページ（Web）

**目的**: FIT-CONNECT のサービス紹介ランディングページを作成する（fit-connect リポジトリ）

**概要**: 要件は実装着手時に詳細化する

### タスク

- [x] **4.1 ページ構成・デザイン**
  - [x] ワイヤーフレーム・セクション構成の策定
  - [x] デザイントークン適用（Noto Sans JP、border-radius: 6px）
  - [x] レスポンシブデザイン（モバイル/タブレット/デスクトップ）

- [x] **4.2 ヒーローセクション**
  - [x] キャッチコピー・CTA ボタン
  - [x] アプリスクリーンショット or モックアップ表示

- [x] **4.3 機能紹介セクション**
  - [x] 主要機能の紹介（メッセージ・記録・ワークアウト等）
  - [x] アイコン・イラスト付き説明カード

- [x] **4.4 料金・CTA セクション**
  - [x] 料金プラン表示（あれば）
  - [x] サインアップ/問い合わせ CTA
  - [x] フッター（利用規約・プライバシーポリシーリンク）
  - 補足: 4.1〜4.4 は LP実装 2026/07/12、PR: feature/landing-page。実績・お客様の声はリリース前のため未掲載

- [ ] **4.5 SEO・パフォーマンス**
  - [x] メタタグ・OGP 設定
    - layout.tsx の metadata（metadataBase/title template/OGP/Twitter Card）+ robots.ts + sitemap.ts + opengraph-image.tsx（2026/07/12、同PR。URL は NEXT_PUBLIC_APP_URL で切替、src/lib/siteConfig.ts に一元化）
  - [ ] Lighthouse スコア最適化
  - [x] アナリティクス導入（ツール選定はオーナー判断待ち）
    - GA4 選定（2026/07/12 オーナー決定）。コード実装済み・計測IDの設定待ち（手順書: 2026-07-12-ga4-setup-guide.md）

---

## フェーズ5: セキュリティ・基盤修復【緊急】

**目的**: 未認証アクセス可能な個人情報の穴を即時封鎖し、スキーマドリフトを解消して以後の全フェーズの土台を正常化する
**詳細設計**: カタログ カテゴリ7 / 規模: 合計 3〜4日

### タスク

- [x] **5.1 anon ポリシー DROP + LINE レガシー撤去**（cat7 1-A + 6-A、同一PR推奨・〜1日）
  - [x] `clients` の anon 全行 SELECT/INSERT/UPDATE ポリシー3本を DROP する migration
  - [x] `/liff` ページ・`/api/line/webhook`・`saveLineUser.ts` の削除、`line_user_id` 型参照の整理
  - [x] 適用後、anon キーで `clients` が 0 行になることを確認
  - [x] （後続・任意）anon への書き込み系 GRANT の REVOKE（cat7 1-B、安定稼働1〜2週間後）
    - ⚠️ 2026-09-22 訂正: REVOKE した migration は実在せず、リモートでも anon は clients / messages に `arwdDxt` のままだった。clients の INSERT / UPDATE と messages の INSERT / UPDATE / DELETE は 5.8 で剥奪。clients の DELETE・両テーブルの TRUNCATE・他テーブルは未実施
  - 2026-07-10 完了（PR #62）。リモート適用済み・anon キーで `clients` が 0 行になることを検証済み
- [x] **5.2 migration 欠落修復パック**（cat7 3-A / 4-A + 追加発見分、〜2日）
  - [x] `client_notes` の CREATE TABLE 復元 migration（冪等・リモート実スキーマと `db diff` で照合してから）
  - [x] `workout_assignments.status` 列の追認 migration + バックフィル（`is_completed` の段階廃止は別タスク）
  - [x] `clients.fcm_token` / `trainers.fcm_token` カラムの追認 migration（フェーズ7の device_tokens 移行の前提）
  - [x] `profile-images` / `client-notes` Storage バケットの作成 migration（現状コード管理外）
  - [x] ローカル `supabase db reset` が通ることを確認
  - 2026-07-10 完了（PR #63）。実際のドリフトは上記に加え workout 系全域（workout_plans / workout_exercises / workout_assignments / workout_assignment_exercises）・tickets 系・Seed.sql にまで及んでいたため、修復 migration 3本（`20260710010000`〜`010002`）で追認
  - 空DBからの `supabase db reset` が通ることを確認し復旧済み
- [x] **5.3 pg_cron の migration 化**（cat7 5-A、〜1日）✅ 完了（cron 失敗の監視を 2026-11-07 にリリース。下記）
  - [x] Vault に `project_url` / `service_role_key` を登録（手順書: `docs/tasks/2026-07-10-cron-vault-setup.md`）✅ ユーザー登録済み（2026-09-12、URL一致・旧形式JWTキーであることを確認）
    - ⚠️ 2026-09-12 本番 dry run で 401: 関数の `Authorization === Bearer ${SUPABASE_SERVICE_ROLE_KEY}` 文字列比較が、Vault の旧 service_role キー（プロジェクト作成時の正規JWT）と一致しなかった（本番の関数に入っている値が別物）
  - [x] cron → Edge Function の認証を新 secret キーへ移行（2026-09-12、ブランチ `fix/auto-skip-session-plans`）
    - `_shared/service_auth.ts` 新設: `apikey` ヘッダーを `SUPABASE_SECRET_KEYS`（+ローカルの `SUPABASE_SECRET_KEY`）と定数時間比較。互換で旧 Bearer service_role も許可（旧キー廃止の2026年末に削除）。`auto-skip-workouts` / `cleanup-ai-images` に適用し、config.toml で両者 `verify_jwt = false`
    - migration `20260912000000_cron_use_secret_key.sql`: 2ジョブの command の headers だけを `apikey: Vault secret_key` に書き換え（schedule / active は据え置き・冪等）
    - ローカル検証: 認証マトリクス12ケース（新方式200 / 1文字違い・anon・Bearer secret・認証なし 401 / 旧Bearer互換200）＋ cron の command をそのまま実行して pg_net→関数→DB更新まで 200
  - [x] Vault に `secret_key`（新 secret キー `default`）を登録 ✅ ユーザー登録済み（2026-09-12、`sb_secret_` 形式を確認）
  - [x] 2関数をデプロイ（verify_jwt=false）+ migration `20260912000000` をリモート適用（2026-09-12）。本番 dry run（pg_net + Vault secret_key の apikey）で2本とも 200
  - [x] `auto-skip-workouts` の cron を pg_cron + pg_net で migration 化（2026-07-10、`20260710020000_codify_cron_jobs.sql`）
  - [x] `cron.job_run_details` の失敗監視ジョブの設計と実装（統合判断7-3）— 実装済み（2026-11-01、ブランチ `feature/cron-failure-monitor`、設計書 `docs/superpowers/specs/2026-11-01-cron-failure-monitor-design.md`）。#112 でマージし、2026-11-07 にリリース（下記）
    - 実装: migration `20261101000000_cron_health_monitor.sql` 1本（発射の記録 `cron_http_requests`・見つけた問題 `cron_health_problems`・応答の分類の純関数 `cron_http_result_problem`・確認の本体 `run_cron_health_check`・HTTP の4本の command の先頭を置き換えて `request_id` を記録する形に・cron `check-cron-health`（`40 11,21 * * *` = 06:40 / 20:40 JST）を無効で登録・末尾で最終形を検査）/ Edge Function `check-cron-health` 新設（問題があるときだけ secret `CRON_ALERT_TRAINER_IDS` のトレーナーへ1通の Web Push。届いたら `notified_at` を埋め、届かなければ次の確認で送り直す。`test_notification` で経路を試せる）+ 純関数 `_shared/cron_health.ts` / `_shared/push.ts` に種別 `cron_failure` / `config.toml` で verify_jwt = false。Web・Mobile は変更なし
    - 設計の要点: (1) `request_id` に一意制約を付けない（設計レビューで発見。`net.http_request_queue_id_seq` は UNLOGGED で異常終了や復元の後に 1 に戻るので、一意制約があると cron の INSERT が重複で失敗し、同じトランザクションの `net.http_post` も巻き戻って本番の HTTP の cron が止まる。応答との照合は `r.id = q.request_id AND r.created >= q.requested_at`）(2) `pg_net` 0.14.0 はタイムアウトでも `timed_out` を埋めない（`status_code` も `timed_out` も NULL で、`error_msg` が `Timeout of 60000 ms reached...`。分類は `error_msg` も見る）(3) 2026-10-04 の設計書 §14 の「関数側で記録する」案は採らなかった（設計書 §3。関数を4本変更して再 deploy する必要があり、共通のラッパーの不具合が本番の4本を同時に止める。関数に届かない失敗（401・404・接続失敗）は「記録が無い」としか分からず、原因が残らない。今回の案は関数に触らず、HTTP のステータスと本文がそのまま読める）
    - [x] 検証: SQL テスト全19本 PASS（新規 `cron_health_check_test.sql`・`cron_jobs_test.sql` を5本のジョブに拡張）/ `deno test` の `_shared` 全体 91 件 PASS / `deno check` 4本 OK / 負の対照 92 種類ですべてテストが落ち、migration の末尾の検査の異常9種類もすべて止まった / 隔離スタックの通しの確認（自己署名の HTTPS 受け口 + ホストの Deno + 本物の pg_cron と pg_net）で実際の 401・500・タイムアウト・接続失敗の形まで確かめた。実ブラウザでの表示と Edge Runtime 上の実行は、リリース手順で確かめる
  - [x] **オーナー作業（リリース）** ✅ 2026-11-07 にオーナーが実施（`db push`・secret・deploy・dry run・テスト通知（Chrome に届いた）・cron の有効化）（手順書 `docs/tasks/2026-07-10-cron-vault-setup.md` §7。順序は §7-0）: PR を `develop/1.0.0` へマージ → 未適用が `20261101000000` の1本だけであることを確かめて `supabase db push` → `supabase secrets set CRON_ALERT_TRAINER_IDS=<自分の trainer_id>` → `supabase functions deploy check-cron-health` → dry run → テスト通知 → cron を有効化 → 翌日に Claude が読み取りで確認。`db push` から有効化までは一度に行い、ジョブの時刻（03:00・04:00・06:10・20:00 JST）をまたがない
  - [x] 運用の確認（Claude が本番を読み取りで確認。2026-11-14 と 11-23）
    - 確認 `check-cron-health` は 11/7 20:40〜11/23 06:40 の 32 回すべて succeeded
    - HTTP の4本（`auto-skip-workouts` 03:00・`cleanup-ai-images` 04:00・`notify-trainer-alerts` 06:10・`send-session-reminders` 20:00 JST）の要求は各16件・計64件で、すべて次の確認で照合済み
    - 見つけた問題は1件: 11/16 03:00 の `auto-skip-workouts` が `HTTP 503`（`upstream connect error or disconnect/reset before headers ... connection termination`。関数の手前で接続が切れた一時的な失敗）。06:40 の確認で見つかり、運営へ通知（`notification_logs` は `sent=1/1`）。翌日以降の実行は問題なし
  - 発見事項（2026-07-10 リモートDB実測）:
    - `issue_recurring_tickets()` 関数 + cron ジョブ `issue-recurring-tickets` も migration 管理外だった → `20260710020000` で追認（既存ジョブには触れない存在チェック付き・リモート no-op）
    - `auto-skip-workouts` は Edge Function がデプロイ済み ACTIVE なのに cron が存在せず、機能が休眠していた → **無効(inactive)状態で cron 登録**。有効化すると現存25件の期限切れ pending 課題が初回実行で一括スキップされるため、有効化は繰越問題（cat2 8-A）修正後にユーザー判断
- [x] **5.4 RLS の CI テスト基盤**（統合判断7-4、任意だが推奨）— #132 で 2026-11-28 にマージ（ブランチ `feature/rls-ci-tests`。オーナー決定: GitHub Actions で流す）。DB・アプリの変更は無い
  - [x] anon/authenticated/他人ロールでのアクセス可否テストを `supabase/tests/` に新設（再発防止）: `supabase/tests/rls_baseline_test.sql`。表の一覧は `pg_class` から取るので、表を足すと自動で対象になる
    - 静的な確認: public の表はすべて RLS が有効 / view は `security_invoker = true`（materialized view は置かない）/ 条件の無いポリシー（`true`）で public・anon・authenticated に効くものは許可リストにあるものだけ（今は `trainers_select_anon` と `app_config_select_all`。理由をテストに書いた。`trainers_select_all` は 5.13 で置き換えた）
    - データの用意: トレーナー A と顧客 CA、他人のトレーナー B と顧客 CB を作り、30 の表すべてに A / CA の行を入れる。このテストが行を入れていない表があれば FAIL（新しい表を足した人に、行の追加と RLS の判断を促す）
    - 振る舞いの確認: anon / B / CB で全部の表に SELECT・UPDATE・DELETE を試し、A / CA の行が見えない・届かないこと。UPDATE・DELETE は列を読まない形で全行に試し、一時的なトリガーで届いた行を記録する（行は変えない）。見えてよい表は許可リスト（`trainers` は anon だけ〈5.13 から〉・`app_config`）
    - 扱わないこと: INSERT、持ち主ができること、顧客とトレーナーの間の細かい権限（表ごとのテストで）
  - [x] 全テストを流すスクリプト `supabase/tests/run_all.sh`: `*_test.sql` を名前順に流し、終了コード 0 と最後の行の `PASSED` で判定。流す前に、DB に当たっている migration の版を `supabase/migrations` と突き合わせる（合わなければ流さない）。手元の流し方・テストの決まり・CI は `supabase/tests/README.md`
  - [x] CI: `.github/workflows/supabase-db-tests.yml`（Supabase DB tests / ジョブ `SQL tests`）。`main`・`develop/**` への PR と push で、`supabase/**` が変わったとき（と手での実行）。Supabase CLI 2.120.0 で `supabase db start`（DB のコンテナだけ。migration を当てる）→ `run_all.sh`。seed は CI の作業ディレクトリの config で止める。秘密の値は使わない。アクションはコミットの SHA で固定
  - [x] 確認（手元。隔離スタックに CI と同じ手順）: 22 本すべて成功（全体 1.4 秒）。負の対照: 表の RLS を無効にする・anon に `USING (true)` のポリシーを足す・行を入れない表を足す・RLS を素通りする view を足す・他人に UPDATE を通すポリシーを足す、のどれも狙った確認が FAIL。スクリプトは、テストの失敗・`PASSED` の無い出力・migration の版の不一致・コンテナが無いときに止まる
  - [x] GitHub の上での最初の実行の確認（この PR の CI）: 2026-11-28 に成功。migration 76 本を当て、22 本すべて成功（テストは 2.08 秒、ジョブ全体は 1 分 3 秒で、20 分の上限に十分収まる）。seed は止まっていた。警告は、アクションの Node 20 の非推奨（Node 24 で動かされた。下のフォローアップ候補）と、`supabase/config.toml` の `[inbucket]` の非推奨だけ
  - [ ] （オーナー）`SQL tests` をマージの必須条件にするか（GitHub の branch protection）。paths で絞っているので、そのまま必須にすると `supabase/**` を変えない PR がチェック待ちで止まる（README）
  - [ ] （フォローアップ候補）手薄な表の表ごとのテスト（INSERT と持ち主の権限）: `push_subscriptions`・`user_consents`・`ai_estimation_logs`・`trainer_billing` など
  - [ ] （フォローアップ候補）anon・authenticated に、多くの表で TRUNCATE・TRIGGER などの既定の権限が残っている（Supabase の既定。TRUNCATE には RLS が効かないが、PostgREST からは呼べない）。5.11 のフォローアップ候補（TRUNCATE の剥奪）とまとめて扱う
  - [ ] （フォローアップ候補）固定したアクション（checkout v4・setup-cli v1）は Node 20 で動く。非推奨の警告が出たら新しい版へ
  - [x] 5.4 の作業で見つかった1点は、5.13 で直した（2026-11-28 に本番へ適用）
- [x] **5.5 チケット系ほか API Route の認証ハードニング**（cat7 派生、〜1日）
  - [x] `src/lib/api/guards.ts` を新設: `requireTrainer()`（@supabase/ssr の cookie セッション認証・401）+ `notFoundResponse()`（404）+ `trainerOwns*` 所有検証10種（client/ticket/template/subscription/note/message/plan/assignment/assignmentExercise/session）。ユニットテスト付き
  - [x] 未認証で `supabaseAdmin`(service_role) を使い、リクエストの trainerId/clientId/userId を無検証で信頼していた **22 ルートファイル（全32 export メソッド）** をガード。trainer_id は必ず `auth.user.id` から導出、対象リソースの所有をサーバー側で検証（RLS バイパス穴の封鎖）
  - [x] レスポンス規約: 未認証→401 `UNAUTHORIZED` / 非所有・不在→404 `NOT_FOUND` / trainers/[id] の id≠self のみ 403 `FORBIDDEN`
  - [x] フロントの fetch から now-ignored な trainerId/userId 送信を撤去（挙動不変のクリーンアップ）
  - [x] 対象外: `/api/billing/*`（既にセッション認証）・`/api/stripe/webhook`（署名認証）・`/api/push-notify`（supabaseAdmin 不使用・PUSH_API_KEY ゲート）
  - [x] tsc / vitest 70 / lint 0 / next build 通過。ブラウザでチケット・カルテ CRUD / メッセージ送信を確認、未ログイン時に対象12ルートが 401 を返すことを curl で確認
  - 2026-07-13 完了（PR fix/api-auth-hardening）。フェーズ6.3 の billing 認証パターンを全ルートに横展開
- [x] **5.6 SECURITY DEFINER 関数の権限是正**（2026-09-13 発見・実装、ブランチ `fix/definer-function-privileges`）✅ 完了（#87 マージ・リモート適用 2026-09-22）
  - 発見（リモートの読み取り専用照会）: `calculate_achievement_rate` / `check_goal_achievement` / `issue_recurring_tickets` / `mark_messages_as_read` の4本が SECURITY DEFINER（owner postgres = RLS バイパス）で、EXECUTE が PUBLIC / anon / authenticated / service_role に付いていた（3本は search_path 未設定、mark_messages_as_read は search_path=public）。アプリ同梱の公開 anon キーだけで PostgREST RPC から呼べ、顧客 UUID があれば目標体重・体重記録を推測でき、定期チケット発行（書込み）も任意に起動できた
  - [x] 呼び出し元の全数調査（Web / Mobile / Edge Functions / SQL 関数・トリガー・ポリシー / cron.job）→ 最小ロールを決定
    - calculate_achievement_rate: Mobile（本人）+ parse-message-tags（service_role）→ authenticated / service_role + 本文で「本人 / 担当トレーナー / service_role / クレーム無しの直接DB接続」のみ許可（それ以外は `ACHIEVEMENT_RATE_FORBIDDEN` 42501）
    - check_goal_achievement: parse-message-tags のみ → service_role のみ（Mobile の `isGoalAchievedProvider` は UI 未使用のまま）
    - issue_recurring_tickets: cron `issue-recurring-tickets`（postgres = オーナー）のみ → EXECUTE 付与なし（オーナーのみ）
    - mark_messages_as_read: Mobile（本人）のみ → authenticated のみ（Web は messages への直接 UPDATE）
  - [x] migration `20260913000500_capture_remote_definer_functions.sql`: リモートにしか無かった mark_messages_as_read と、リモートでだけ本体が変わっていた calculate_achievement_rate（開始体重 NULL 時に最古の体重記録へフォールバック）を一言一句追認（リモートには no-op。本体の md5 一致を確認）。dump 後にリモートが変わっていたら push を中断するドリフトガード付き
  - [x] migration `20260913000510_harden_definer_functions.sql`: 4本とも `SET search_path = ''` + 完全修飾、PUBLIC / anon の EXECUTE 剥奪とロール別の最小付与、calculate_achievement_rate の呼び出し元チェック、cron 実行ロールが EXECUTE を失う場合に migration を中断するガード、ドリフトガード
  - 注: 当初 000310 / 000320（リモート適用済み 000300 と保留中の 000400 の間）で作成したが、作業中に PR #86 の 000400 がリモートへ適用されたため、順序どおり push できるよう 000500 / 000510 に振り直した
  - [x] テスト `supabase/tests/definer_functions_privileges_test.sql`（クレーム無し anon / クレーム付き anon / 本人 / 他人の顧客 / NULL・存在しない顧客 ID / 担当・他人トレーナー / service_role / sub 無しクレーム / postgres・cron 経路 / カタログ固定 + grantee 集合の完全一致）。拒否は SQLERRM で本文チェック（`ACHIEVEMENT_RATE_FORBIDDEN`）と GRANT 層（`permission denied for function`）を区別。負の対照6本で各ケースの判別力を確認
  - [x] ローカル検証（共有スタックは別セッションが migration 検証に使用中だったため、隔離スタック `fit-connect-definer-qa` で実施）: `supabase db reset` 後に supabase/tests/*.sql 全8本 PASS / PR #86 と合わせた構成で全9本 PASS / リモート同等状態（000400 + リモートにだけあった定義）から 000500・000510 を差分適用して全9本 PASS（ドリフトガードの期待 md5 とリモートの本体が一致）/ PostgREST 経由（v12.2.3 = 本番と同版）で anon・publishable キー 401、他人の達成率 403、本人・担当トレーナー・service_role・sb_secret キー 200 の 20 ケース PASS
  - [x] リモート（読み取り専用）: PR #86 + 本 PR のツリーから `supabase db push --dry-run` → 未適用は 000500・000510 の2本のみ。引き渡し直前の再 dump で4本の本体 md5 がガードの期待値と一致（dump 以降のドリフトなし）・EXECUTE は依然 anon 等に付いたまま（= 未是正）であることを確認
  - [x] ✅ オーナーがリモート適用（2026-09-22。000500・000510 とも適用済みを migration list で確認）。当時のメモ → リモートには PR #86 の 000200〜000400 が適用済みのため、push は **PR #86 と本 PR の両方が入ったツリー**（両 PR を develop へマージ後の develop）から行う（本ブランチ単体だと「Remote migration versions not found」で止まる）。直前に `supabase migration list --linked` と `supabase db push --dry-run` で未適用が 000500・000510 の2本だけであることを確認してから `supabase db push`（`--include-all` 不要。feature/client-alerts の 20260914* が先にリモートへ入った場合のみ必要になる）
  - [x] 適用後の EXECUTE マトリクスを `has_function_privilege` で確認（2026-09-22: 4本とも anon 不可・search_path 固定、issue_recurring_tickets は付与なし、mark_messages_as_read / calculate_achievement_rate は authenticated、check_goal_achievement は service_role のみ）。残: Advisor の警告と、適用後初回の cron issue-recurring-tickets（2026-09-23 09:00 JST）の成功確認。元の手順 → / Advisor で anon 実行可能 SECURITY DEFINER・search_path 未固定の警告が4本分消えたことを確認 / 翌 00:00 UTC 以降に `cron.job_run_details` で `issue-recurring-tickets` の成功を確認（cron の失敗は通知されないため）
  - [ ] （フォローアップ候補）~~同型の `can_edit_message(uuid)`（SECURITY DEFINER・search_path 無し・anon EXECUTE。任意メッセージの作成時刻が5分以内かを判定できる）の是正~~ → 5.10 で対応 / リモートにだけある重複インデックス `idx_messages_unread`（`idx_messages_receiver_unread` と同定義）の整理 / ~~messages の受信者 UPDATE ポリシー（`Receivers can mark messages as read`）+ authenticated のテーブル全体 UPDATE 権限により、受信者が read_at 以外の列（content 等）も更新できる件~~ → 5.8 で対応 / `issue_recurring_tickets` の同時実行で二重発行しうる件（`FOR UPDATE SKIP LOCKED`。EXECUTE がオーナーのみになったため優先度低）/ 未使用の Mobile `GoalRepository.checkGoalAchievement`・`isGoalAchievedProvider` の削除
- [x] **5.7 parse-message-tags の本番 URL 直書きと未認証の是正**（2026-09-22 発見・実装、ブランチ `fix/parse-message-tags-webhook`）✅ 完了（#89 マージ・リモート適用・deploy 2026-09-22）
  - 発見1（ローカルが本番を呼ぶ）: トリガー関数 `call_parse_message_tags()`（最新定義 20260719000000、SECURITY INVOKER）が本番の Edge Function URL を直書きして `net.http_post` していたため、ローカル・隔離スタックでコミットされたメッセージ（Seed.sql・QA・API テスト）がすべて本番の parse-message-tags に送られていた。2026-09-22 に本番の `notification_logs` へ 18 行（kind='message'・status='skipped'・user_id = Seed.sql のプレースホルダー `11111111-…` / `22222222-…`、10:34〜10:37 UTC）が書き込まれていた。**その後の読み取り照会で実数は 186 行**（2026-07-26 〜 2026-09-22 12:13 UTC。notification_logs 新設の直後から、seed 投入のたびに書かれていた。本番に存在しない user_id の行はこの 2 UUID の分だけ、*_records への混入は 0 件）。push と記録が作られなかったのは、プレースホルダー UUID が本番に存在しなかったからにすぎない
  - 発見2（関数が未認証）: parse-message-tags は verify_jwt=false で呼び出し元の認証が無く、POST された record（id / content / sender_id / created_at）を信用して service role で記録の作成（任意の client_id・recorded_at）・message_id 単位の削除・tags 補完・通知を行っていた。URL を知っていれば誰でも任意の顧客の健康記録を偽造・削除できた（ローカルの負の対照で、旧関数に認証なしの偽 POST を送ると recorded_at=2000-01-01 の体重記録が作られることを確認）
  - [x] migration `20260922000100_secure_parse_message_tags_webhook.sql`: 送信先を Vault `project_url` + `/functions/v1/parse-message-tags`、認証を Vault `secret_key` の `apikey` ヘッダーに（cron と同方式）。**どちらかが未登録・空なら送らず WARNING `PARSE_MESSAGE_TAGS_SKIPPED`**（フォールバック URL なし。project_url が NULL だと queue の NOT NULL 違反でメッセージ INSERT 自体が落ちるため skip 分岐は必須）。Vault を読むためトリガー関数自体を SECURITY DEFINER + `SET search_path = ''` にし、EXECUTE を PUBLIC / anon / authenticated / service_role から剥奪（トリガーの発火は EXECUTE を検査しない。ヘルパー DEFINER 関数に分けると authenticated に EXECUTE を付けざるを得ず、secret 漏洩か任意 payload の送信経路になるため採らない）。payload は旧関数との互換のため現行と同一。md5(prosrc) のドリフトガード付き（期待値 = 20260719 本体 = 2026-09-22 のリモート dump）
    - 当初 000000 で作成したが、並行ブランチ `fix/rls-column-write-guards` が同じ `20260922000000` を使っていたため 000100 に変更
  - [x] Edge Function `parse-message-tags`: 本文を読む前に `_shared/service_auth.ts` の `isServiceRequest` で認証（失敗は 401）→ payload は type と record.id だけを使い、messages を service role で取り直して DB の値だけで処理 → 記録の作成・削除・tags 補完は `sender_type = 'client'` のときだけ（トレーナー発のメッセージは通知のみ）
  - [x] テスト `supabase/tests/parse_message_tags_webhook_test.sql`: カタログ（DEFINER / search_path / grantee が postgres のみ / 本番 ref を含まない）・トリガー定義・直接呼び出しの GRANT 層拒否・Vault 未登録/片方/空文字で送らない（Seed.sql 経路含む）・登録時は apikey 付きで 1 件（Authorization なし・payload 8 キー）・content の UPDATE / 既読化 / トレーナー発 / SAVEPOINT のロールバック。負の対照 10 本（旧定義・GRANT 付与・skip 無し・フォールバック URL・Bearer 送信・payload キー欠落・空文字未対応 ほか）で各ケースの判別力を確認
  - [x] ローカル検証（共有スタックは使わず隔離スタック `fit-connect-pmt`・ポート 5572x・seed 無効で実施）: `db reset --no-seed` 後 supabase/tests/*.sql 全13本 PASS（seed 投入後も全13本 PASS）/ **Vault 空で Seed.sql をコミットしてもメッセージ 6 件・pg_net の要求 0 件・応答 0 件**（= ローカルから本番を呼ばない）/ E2E 23 ケース PASS（Vault に `http://kong:8000` + ローカル secret キーを登録し、PostgREST 経由の顧客メッセージ → トリガー → pg_net → 関数 → weight_records 作成・編集で置き換え・トレーナー発は記録なしで通知のみ / 認証なし・publishable・anon JWT・ユーザー JWT・Bearer sb_secret の偽 POST は 401 / secret キー付きでも payload の偽フィールドは無視され DB の値が使われる / RPC から呼べない）
  - [x] リモート（読み取り専用）: `supabase db dump --linked` で関数本体が repo（20260719）と一致し、EXECUTE が anon / authenticated / service_role に付いていることを確認 / `db push --dry-run` → 未適用は 20260922000100 の 1 本のみ
  - [x] ✅ オーナーがリモート適用・deploy（2026-09-22）。読み取り照会で確認: migration 20260922000100 適用済み・トリガー関数が新定義（md5 7e1f0350…・SECURITY DEFINER・EXECUTE は postgres のみ）・parse-message-tags v22・13:29 UTC のタグ付きメッセージ（#体重）で weight_records（source=message、67kg）が作られ pg_net の応答は 200。元の手順 → **オーナー作業（順序厳守）**: ① Vault の `project_url` / `secret_key` の存在確認 → ② `supabase db push`（migration）→ ③ `supabase functions deploy parse-message-tags --no-verify-jwt` → ④ 認証なし POST が 401・タグ付きメッセージで記録が作られること・`net._http_response` が 200 を確認。逆順（関数を先に deploy）にすると、push までの間トリガーの要求がすべて 401 になりタグ解析・記録・通知が失われる
  - [ ] （任意・オーナー判断）本番の `notification_logs` の Seed.sql 由来の行（186 行）の確認と削除（確認 SQL・削除文は PR #89 の説明に記載。user_id で絞るので件数によらず有効）
  - [x] ~~残存リスク（本タスクの範囲外）~~ → 5.8（`fix/rls-column-write-guards`）で対応: 受信者 UPDATE ポリシー（`Receivers can mark messages as read`）が列を制限しないため、メッセージの受信者が sender_id / sender_type / content を書き換えて on_message_update → 記録作成を起こせる。`fix/rls-column-write-guards`（列単位の書き込みガード）で塞ぐ前提。それまでは「DB の sender_id を使えば送信者本人の記録しか作られない」は INSERT 経路についてのみ成り立つ
- [x] **5.8 clients / messages の列単位書き込みガード**（2026-09-22 実装、ブランチ `fix/rls-column-write-guards`、#90）— リモート適用済み（2026-10-12 に本番の migration 一覧で確認。適用日は不明）
  - 発見（2026-09-13 リモートの pg_policies 読み取り照会）: 行レベルの WITH CHECK が所有者列しか縛っておらず、(1) 顧客が自分の clients 行の `trainer_id`（任意トレーナーへの紐づけ・担当外し）/ `created_at`（`'-infinity'` 等。フェーズ9 は登録日に使う）/ トレーナーが決める列を書き換え可能 (2) messages の INSERT で receiver_id / receiver_type / sender_type / read_at / created_at を偽装可能 (3) 送信者の UPDATE で全列（created_at を動かせば5分の編集枠も延長）(4) 受信者の UPDATE で本文・タグ・メタデータまで書き換え可能。anon にも INSERT / UPDATE の GRANT が残っていた
  - [x] 正規の書き込み経路の全数調査（Mobile: clients 11 箇所・messages 5 箇所 / Web: authenticated の直接書き込みは既読化 1 箇所のみ、他は supabaseAdmin / Edge Function・DEFINER 関数）→ 列ごとに「誰が書いてよいか」を決定（表は migration ヘッダー）
  - [x] migration `20260922000200_column_write_guards.sql`（ポリシーは無変更）
    - clients: 書き手のロールが違う（顧客 = authenticated / トレーナー = service_role）ので **列レベル GRANT**（INSERT 6 列 / UPDATE 9 列。trainers の 20260712000000 §4 と同方式）+ `clients_guard_protected_columns`（client_id / trainer_id / created_at は同値の再送のみ可 = 登録 upsert のリトライ用。INSERT で created_at = now()）
    - messages: 送信者・受信者とも authenticated なので **BEFORE トリガー**。`messages_guard_insert`（sender_id → sender_type が実体と一致 → 受信者が相手 → 返信先が同じ会話 の順に検証し、created_at / read_at / is_edited / edited_at / updated_at を強制）/ `messages_guard_update`（許可列 diff: 送信者は5分以内のみ content / tags、受信者は read_at の NULL → now() のみ）
    - `current_user` が authenticated / anon のときだけ制限（service_role・SECURITY DEFINER の mark_messages_as_read は素通し）。anon の書き込み GRANT を剥奪し、トリガーでも `ANON_WRITE_FORBIDDEN`。末尾で権限の最終形を検査し、想定外なら migration ごと中断
  - 挙動の変化: 顧客による trainer_id の変更（乗り換え）は不可（UI は無い。付け替えは service_role の管理操作）/ Mobile 編集の edited_at（offset 無しの端末時刻で 9 時間ずれていた）と Web 既読化の read_at（ブラウザ時計）はサーバー時刻に置き換わる
  - [x] テスト `supabase/tests/column_write_guards_test.sql`（禁止系は固定コードまたは permission denied まで一致させる / 正規経路の回帰 / クレーム付き anon / GRANT を戻した anon / カタログ）。TDD で実装前に FAIL を確認、負の対照（トリガー削除・テーブル GRANT 復活・anon GRANT 復活・返信先チェックの弱体化・5分条件の除去など）で判別力を確認。コードレビュー（Critical なし）の指摘で自分宛てメッセージの5分条件・末尾の権限検査・追加ケースを反映
  - [x] 検証（隔離スタック `fit-connect-colguard`。共有スタックは不使用）: supabase/tests 全14本 PASS（#88 の3本・#89 の webhook テストを含む）/ リモートへの `db push --dry-run` で未適用が 20260922000200 の1本だけであることを確認（当初 000000 で作成したが、#89 の 000100 が先にリモート適用されたため振り直し）/ PostgREST 経由でアプリと同じリクエストを再現する API リプレイ 47 ケース PASS（postgrest-dart の upsert 形式を含む）/ Web vitest 350・Mobile flutter test 253 PASS / Web UI QA（既読化・送信・編集・realtime 既読・顧客編集・全メニュー）/ Mobile UI QA（招待コード → マジックリンク → プロフィール登録 upsert → オンボーディング → 既読 RPC → 送信 → 編集 → 名前変更 → 全タブ）
  - [x] ✅ リモート適用済み（2026-10-12 に本番の migration 一覧（読み取り）で `20260922000200` を確認。適用日は不明）。当時の手順 → （オーナー作業）リモート適用: 本 PR を develop へマージ後、develop から `supabase migration list --linked` → `supabase db push --dry-run`（未適用が 20260922000200 の1本だけであること）→ `supabase db push`（--include-all 不要）
  - [ ] （オーナー作業・適用後）確認 SQL: clients / messages の `relacl` と clients の列 ACL、トリガー3本、ガード関数3本（prosecdef = false・search_path 固定）— 済んだかは未確認（2026-10-12 時点）
  - 発見（2026-09-22）: `call_parse_message_tags()` が本番 URL を直書きしていたため、ローカル・隔離スタックの messages INSERT（Seed.sql 含む）が本番の parse-message-tags を呼んでいた → 5.7（#89）で是正済み（Vault 未登録のローカルでは呼ばない）。本番 `notification_logs` のローカル由来の行は 5.7 の任意作業を参照
  - 別タスク化: `PUT /api/clients/[client_id]` の IDOR（body.clientId が検証済みのパス ID を上書きする）→ 5.9 で修正
  - [ ] （フォローアップ候補）messages の重複 INSERT / SELECT ポリシーの整理 / clients の anon DELETE・両テーブルの TRUNCATE 剥奪（cat7 1-B の残り）/ 登録時の trainer_id 自由選択（初回 INSERT は任意のトレーナーを選べる = QR 設計どおりだが、招待トークン化の検討余地）/ Mobile の生エラー表示（登録リトライで別トレーナーの QR を使った場合・管理者付け替え後の送信で 42501 がそのまま出る）/ 20260914000100 のコメント（ブラウザ時計の read_at 等）が本 migration 適用後は古くなる / 死にコード（Mobile goal_repository の目標更新・message_repository.delete、Web sendMessage.ts）
- [x] **5.9 顧客編集 API の IDOR 修正**（2026-09-22 発見・実装、ブランチ `fix/client-edit-idor`）
  - 発見: `PUT /api/clients/[client_id]` はパスの `client_id` で `trainerOwnsClient` を通した後、`updateClient({ clientId: client_id, ...body })` を呼んでいた。`...body` が後ろにあるため body の `clientId` が検証済みのパス id を上書きし、`updateClient` は supabaseAdmin（service_role・RLS バイパス。5.8 の列ガードも service_role は素通し）で `clients` を `WHERE client_id = clientId` で更新する。自分の顧客のパスに `{"clientId":"<他トレーナーの顧客>"}` を送るだけで、他人の顧客の年齢・性別・職業・身長・目標体重・目的・目標・期限を上書きできた（5.5 のガード横展開では「所有検証があるか」は見たが「検証した id が実際に使われているか」は見ていなかった）
  - [x] 修正: body から許可リストの8フィールドだけを分割代入して渡す（他ルートの `const { ... } = body` と同じ流儀）。更新対象は所有検証済みのパスの id に固定
  - [x] テスト `fit-connect/src/app/api/clients/clients-update.test.ts`（6件）: `updateClient` はモックせず supabaseAdmin のクエリビルダを記録し、DB に渡る `eq('client_id', …)` と UPDATE ペイロードを検証。body.clientId での上書き不可 / 許可リスト外キー（client_id・trainer_id・name 等）を書かない / 所有検証はパスの id / 所有しないパスは body に自分の顧客を入れても 404 / 未認証 401 / 編集モーダルと同じ body の正常系。修正前のコードでケース1・2が `eq('client_id', OTHER)` で失敗することを確認（RED）→ 修正後 6/6
  - [x] 横展開: request body を読む `src/app/api/**` の全26ハンドラを確認（2026-09-22 時点）。body をスプレッドしているのは本ルートのみで、他はすべて許可リストの分割代入 + 検証済み id / `auth.user.id` を使用（同型の穴なし）
  - [x] vitest 425/425（develop 3ed1cb7 に rebase 後）/ tsc 0 / lint 0 error / next build 通過 / 未認証 PUT が 401
  - [ ] ブラウザでの編集モーダル確認（chrome-web-qa）は Claude in Chrome が未接続のため未実施（オーナー判断で省略して PR）
  - （参考・未対応）`POST /api/messages/send` の `reply_to_message_id` はアプリ側で所有検証していない（5.8 の `messages_guard_insert` は authenticated のみ対象で、supabaseAdmin 経由の本ルートには効かない）。実害の有無は未確認
- [x] **5.10 残りの関数の search_path 固定とトリガー関数の EXECUTE 剥奪**（2026-09-22〜23、ブランチ `fix/function-search-path-hardening`、#92）— 実装・ローカル検証済み / リモート適用済み（2026-10-12 に本番の migration 一覧で確認。適用日は不明）/ 適用後の確認（Security Advisor の再実行など）は未確認
  - 発端: 5.6 適用後の Security Advisor（get_advisors security、2026-09-22）に残った `0011 function_search_path_mutable` 7本（update_trainer_schedules_updated_at / get_last_messages_for_trainer / get_unread_counts_for_trainer / can_edit_message / update_updated_at_column / update_sessions_updated_at / call_parse_message_tags）と `0028 anon_security_definer_function_executable` 3本（can_edit_message / トリガー関数 enforce_client_limit・enforce_client_note_session_consistency）
  - [x] 呼び出し元の全数調査（Web src / Mobile lib / Edge Functions / リモート dump の public・storage・auth スキーマの関数・トリガー・ポリシー・ビュー / repo の cron migration）: can_edit_message は Mobile の `editMessage`（自分の送信メッセージ・UI 配線済み）だけ。どのポリシーからも使われていない（5分編集ポリシーは条件を直書き）。get_* 2本は Web（トレーナー本人）だけ。トリガー関数 6本はトリガーからしか参照されない
  - [x] リモートの実定義（読み取り専用の `supabase db dump --linked --schema public`）と fresh DB を md5(prosrc) で比較 → 9本とも一致（5.6 の2本を手順の対照に使用）。**追認 migration は不要**
  - [x] migration `20260923000000_harden_function_search_path.sql`（当初 000100 → 000200 で作成したが、#89（000100）・#90（000200 に振り直し）と版が衝突したため、両者と #91 のマージ・リモート適用後に 20260923000000 へ変更）:
    - 9本とも `search_path = ''`。本体が修飾済みの8本は `ALTER FUNCTION ... SET` で本体を変えずに固定（enforce_* 2本は `public, pg_temp` → `''`）。can_edit_message だけ `CREATE OR REPLACE`（`public.messages` 修飾）
    - トリガー関数 6本の EXECUTE を PUBLIC / anon / authenticated / service_role から剥奪（オーナーのみ）。トリガーの発火時には EXECUTE は検査されない
    - can_edit_message: SECURITY DEFINER は維持し、判定対象を**呼び出し者自身の送信メッセージ**（`sender_id = auth.uid()`）に限定。他人のメッセージ・存在しない ID・5分経過はいずれも false。EXECUTE は authenticated のみ（Mobile の編集フローは挙動不変）
    - get_last_messages_for_trainer / get_unread_counts_for_trainer は search_path だけ固定し、権限は変えない（INVOKER なので RLS が行を決める）
    - 9本の md5(prosrc) + SECURITY DEFINER のドリフトガード（dump 以降にリモートの本体が変わっていたら `REMOTE_DRIFT_SINCE_CAPTURE` で中止）。ALTER だけの8本は「既に `search_path = ''`」も許容する。call_parse_message_tags は #89 で作り直されリモートでも固定済みのため、この経路（`REMOTE_DRIFT_ACCEPTED_ALREADY_PINNED` の NOTICE）で通るのが正常
  - [x] テスト `supabase/tests/function_search_path_privileges_test.sql`（GRANT 層: クレーム無し anon / 顧客クレーム付き anon / authenticated / service_role、オーナーの直接呼び出しは 0A000 で対照 / トリガー発火: sessions・trainer_schedules・weight_records・trainers の updated_at、顧客数上限、ノートとセッションの整合、メッセージ Webhook（INSERT・content 更新でキュー投入、既読更新では投入なし）/ can_edit_message の送信者限定 / Web RPC 2本の結果 / カタログと EXECUTE マトリクス）。負の対照で判別力を確認
  - [x] ローカル検証（隔離スタック `fit-connect-searchpath`。seed は無効）:
    - 2026-09-23 develop（#89・#90・#91・#94 マージ後）へ rebase して fresh reset → 本 migration はガードの `REMOTE_DRIFT_ACCEPTED_ALREADY_PINNED` で #89 版の call_parse_message_tags を通して適用 → supabase/tests/*.sql 全16本 PASS（#89 の webhook・#90 の列ガード・#91 のトリアージのテストを含む）
    - rebase 前（2026-09-22）: develop + 本 migration で全13本、本 PR → #89 の順で全14本、#90 → #89 → 本 PR の順で全15本 PASS
    - PostgREST（GoTrue の実ログイン JWT）: can_edit_message は anon キー 401・secret キー 403・顧客の自分の新しいメッセージ true／10分前・受信側・トレーナーから見た顧客のメッセージは false。Web の get_* 2本は従来どおりの結果。トリガー関数は RPC に出ない（404）。顧客数上限・ノートとセッションの整合は PostgREST 経由でも発火
    - 負の対照（anon への GRANT / 送信者条件の除去 / トリガー関数への GRANT 2 種 / search_path の RESET / トリガーの無効化 / 無修飾参照の本体 / 発火しない on_message_insert）で、それぞれ狙ったケースだけが FAIL。Webhook の発火確認は #89 のテストと同じくトランザクション内だけダミーの Vault（`.invalid` の URL）を入れて行い、何も送信しない
    - Web `pnpm test` 425件 PASS（rebase 後）。Mobile は Dart の変更が無く、worktree への `assets/.env` の持ち込みが auto mode で拒否されたため `flutter test` は未実施（呼び出し経路は上の PostgREST 確認で代替）
    - リモート（読み取り専用、2026-09-23）: MCP の SELECT で 8本の本体 md5 がガードの期待値と一致・call_parse_message_tags は #89 版（search_path 空・オーナーのみ）・pg_net 0.14.0 を確認。EXECUTE は依然 anon 等に付いたまま（= 未是正）。`supabase db push --dry-run` の未適用は 20260923000000 の1本のみ
  - [x] ✅ リモート適用済み（2026-10-12 に本番の migration 一覧（読み取り）で `20260923000000` を確認。適用日は不明。リモート最新は `20261003000000`）。当時の手順 → **オーナー作業**: develop へマージ後、`supabase migration list --linked` と `supabase db push --dry-run` で未適用が `20260923000000` の1本だけであることを確かめてから `supabase db push`（#89・#90・#91 は適用済みで、リモート最新は 20260922200000。push のログに call_parse_message_tags の `REMOTE_DRIFT_ACCEPTED_ALREADY_PINNED` NOTICE が出るのは想定どおり）
  - [ ] **オーナー作業（適用後の確認）**（済んだかは未確認。2026-10-12 時点）: SQL エディタで migration ヘッダーの「push 後の確認」クエリを実行（9本とも proconfig `{search_path=""}`、トリガー関数 6本は anon / authenticated / service_role とも false、can_edit_message は authenticated だけ true、get_* 2本は3ロールとも true）→ Security Advisor を再実行し、0011（2026-09-23 時点で6本。call_parse_message_tags は #89 で解消済み）と 0028（3本）が消え、0029 が7本 → 5本になること、本 PR の9本のうち 0029 が出るのは can_edit_message だけであることを確認（既存の get_alert_detection_status / get_my_sessions / calculate_achievement_rate / mark_messages_as_read の 0029 は意図どおり残る）。あわせて Mobile でメッセージ編集（5分以内）ができること、`#体重` などタグ付きメッセージを送って記録が作られること
  - 範囲外（オーナー作業・コード変更なし）: Advisor の `auth_leaked_password_protection`（Auth の漏えいパスワード保護を Dashboard で有効化）と `vulnerable_postgres_version`（Postgres 15.8.1.102 に保留中のセキュリティパッチ → Dashboard の Infrastructure からアップグレード）
  - 発見: ローカルの `supabase db reset` が seed の messages 6件を**本番**の parse-message-tags に送っていた（`call_parse_message_tags` が本番 URL を直書き。本作業の隔離スタックでも reset 直後の net._http_response に 200 × 6。PR #89 のコミットにある本番 notification_logs の Seed.sql 由来 18 行には、本作業の 2026-09-22 11:42 UTC の reset 分が含まれる）。是正は PR #89（5.7）。以降の検証は `supabase db reset --no-seed` で行った

- [x] **5.11 ワークアウトの割り当ての列単位書き込みガード**（2026-11-23 発見・実装、ブランチ `fix/workout-assignment-write-guards`）— #122 でマージ・本番適用済み（2026-11-23）。残りは実際の利用での確認（下）とフォローアップ候補
  - 発見（2026-11-23、10.3 の SQL テストを書く途中）: `workout_assignments` の「Clients can update own assignments」と `workout_assignment_exercises` の「Clients can update own assignment exercises」に WITH CHECK も列の制限も無く、トレーナー用の ALL ポリシーは `client_id` を縛っていなかった。anon / authenticated はテーブル単位の INSERT / UPDATE / DELETE を持っていた（本番の pg_policies・relacl の読み取りで確認）
  - 確かめた影響（修正前のスキーマの隔離スタック。どれも DB に直接届く経路 = PostgREST に authenticated / anon で届く要求での話。本番 Web の未認証の API〈service_role〉からの同じ書き込みは 5.12）: (a) 顧客が自分の割り当ての `plan_id` を他トレーナーのプランに変えると、そのプランの行（題名・説明）が `clients_read_assigned_plans` で読める（`workout_exercises` は顧客用ポリシーが無く読めない）(b) 顧客が `trainer_id` を別のトレーナーに変えると、元のトレーナーから割り当てと種目が消え、付け替え先のトレーナーが読み書き・削除できる (c) トレーナーが authenticated で直接、他トレーナーの顧客に割り当てと種目を INSERT でき、その顧客から見える（そのプランも読める。完了にすると顧客の記録の連続にも数えられる。顧客の担当トレーナーには見えない）(d) 顧客が `trainer_note` / `session_id`（他トレーナーのセッションも可）/ `started_at` / `created_at`（`'-infinity'` も可）、種目の `exercise_name` / `target_*` / `memo` / `order_index` / `linked_exercise_id` / `assignment_id`（自分の別の割り当てへ）を書き換えられ、アプリが扱わないセッション型の割り当ての `status`・種目の `actual_sets` も書ける (e) クレームなしの anon は RLS で 0 行だが、顧客のクレームを持った anon は顧客と同じに書ける。PostgREST 経由でも、顧客の不正な PATCH 10 種が 204 で行を変え、他トレーナーの顧客宛ての POST が 201 になった
  - [x] 正規の書き込み経路の全数調査（Mobile: `workout_repository.dart` の5つ〈種目の完了・セット実績・プランの完了・スキップ・日付の変更〉。2026-04-26 の古い版も同じ列 / Web: すべて supabaseAdmin〈POST・PATCH・DELETE の API Route〉。ブラウザのクライアントは読むだけだが、`deleteSession.ts` の sessions の DELETE が `session_id` の ON DELETE SET NULL を起こす / Edge Functions: `auto-skip-workouts`・`delete-account`〈CASCADE〉）→ 列ごとに「誰が書いてよいか」を決定（表は migration ヘッダー）
  - [x] migration `20261123000100_workout_assignment_write_guards.sql`（ポリシーは無変更）
    - GRANT 層: 両表の INSERT / UPDATE / DELETE を anon / authenticated から剥奪し、authenticated に UPDATE を列単位で付け直す（割り当て: `status` / `assigned_date` / `finished_at` / `client_feedback` / `calories` / `updated_at`、種目: `actual_sets` / `is_completed` / `completed_at`）。SELECT・TRUNCATE と service_role は触らない
    - トリガー層: 表ごとの BEFORE INSERT OR UPDATE OR DELETE のガード（SECURITY INVOKER・`search_path` 固定・EXECUTE は所有者のみ）。`current_user` が authenticated / anon のときだけ制限（service_role と、FK の参照動作の postgres は素通し）。anon は `ANON_WRITE_FORBIDDEN`、authenticated の INSERT / DELETE は `*_WRITE_FORBIDDEN`、UPDATE は 顧客本人（`*_NOT_CLIENT`）・プランが self_guided（呼び出し元の RLS で `plan_type` を引き、読めなければ拒否。`*_NOT_SELF_GUIDED`）・許可列以外が不変（`*_COLUMN_NOT_UPDATABLE`）のときだけ通す
    - プランの種別の判定をポリシーに入れなかったのは、`clients_read_assigned_plans` が `workout_assignments` を参照していて RLS が再帰するため（隔離スタックで 42P17 を確認）
    - 末尾で権限の最終形（anon・authenticated・service_role）・トリガー2本・関数2本の属性と EXECUTE を検査し、想定外なら `WORKOUT_ASSIGNMENT_GUARD_CHECK_FAILED` で migration ごと中断（別の grantor が付けた権限が残る場合に中断することを確認）
  - 挙動の変化: 顧客は自分のセルフガイドの割り当てに対する Mobile の5つの書き込みだけができる。トレーナーは authenticated では両表に書けない（Web は service_role なので変わらない）。anon は書けない。FK の参照動作（セッションの削除で `session_id` が NULL・プラン / 顧客の削除で CASCADE）は、authenticated のトレーナーが消した場合も変わらない
  - 残るリスク（許容。migration ヘッダー）: 許可列の値（`status` の遷移・`finished_at` の時刻・`assigned_date`・`actual_sets` の形など）は検証しない。完了は自己申告。両表の TRUNCATE は 5.8 と同じく範囲外。service_role の API Route はアプリ側の所有検証に頼る。**本番 Web（main）の割り当て・種目・プランの API はログインなしで service_role を使うので、穴1・穴2 と同じ書き込みがそこから引き続きできる**（本 migration は DB に直接届く経路だけを塞ぐ。Web を本番に出すか main を直すまで残る → 5.12）
  - [x] テスト `supabase/tests/workout_assignment_write_guards_test.sql`（49 ケース・128 の確認: 保護列ごとの permission denied・セッション型・他人の行・トレーナーの直接の INSERT / UPDATE / DELETE〈他トレーナーの顧客宛てを含む〉・クレームなし / クレーム付きの anon・表の権限を一時的に戻したトリガー層だけの確認・拒否のあとの全行の不変・Mobile の5つと Web / auto-skip の書き込み・FK の参照動作・顧客の完了が `get_record_streak` に数えられること・カタログ）。TDD で migration の前に FAIL を確認。負の対照9通り（トリガーの削除・表の UPDATE を authenticated に戻す・anon に戻す・self_guided の判定を外す・本人の判定を外す・INSERT / DELETE の拒否を外す・素通しの DELETE で NULL を返す・許可列に `trainer_note` を足す・関数の EXECUTE を戻す）で、それぞれ狙ったケースだけが FAIL
  - [x] 検証（隔離スタック `fit-connect-wag`。共有スタック・本番には接続していない）: `supabase db reset --no-seed` で全 migration を適用 → `supabase/tests` 全21本 PASS / 適用済みの DB への再適用（冪等）/ PostgREST v12.2.3 経由の API リプレイ 44 ケース PASS（postgrest-dart 2.6.0 の `.update(map).eq('id', …)` の形で Mobile の5つ・古い版・不正な変種、トレーナーの JWT の直接の書き込み、anon キー・publishable キー、postgrest-js 1.19.4 の形で Web の POST・PATCH・DELETE と auto-skip、Web のセッション削除）。修正前の状態では同じリプレイの 25 ケースが落ちることも確認（リプレイの判別力）
  - [x] ✅ 本番適用済み（2026-11-23 21:40 ごろ JST。オーナーの依頼で Claude が実施）: #122 のマージ後の develop から `supabase migration list --linked`（未適用は `20261123000100` の1本だけ。本番にしか無い migration も無し）→ `supabase db push --dry-run`（同じ1本だけ。seed・ロールの変更なし）→ `supabase db push`（末尾の検査 `WORKOUT_ASSIGNMENT_GUARD_CHECK_FAILED` も通過）
  - [x] 本番の読み取り（適用前）: 2026-11-23 に Claude が本番を読み取りで確認: authenticator の所属は anon・authenticated・service_role のちょうど3つ。改ざんの5つはいずれも0行（割り当て 46 件）。セッション型で感想のある割り当て7件は、trainer_note・started_at があり calories が無く、トレーナーが Web で記録したもの（アプリが書いたものではない）
  - [x] 適用後の確認（2026-11-23、Claude が MCP の読み取りで実施。migration ヘッダーの「適用後の確認」の3つ）
    - 権限: anon / authenticated が書けるのは、authenticated の UPDATE の9列（割り当て6・種目3）だけ。表単位の INSERT / UPDATE / DELETE は無く、service_role の SELECT / INSERT / UPDATE / DELETE は残っている
    - トリガー・関数: 2表とも、有効なガードのトリガーが1本ずつ（BEFORE ROW の INSERT / UPDATE / DELETE・列の指定なし）。ガード関数は SECURITY INVOKER・`search_path` 空で、どのロールも EXECUTE を持たない。2表の上に他のトリガーは無く、2表を書き換える DB の関数も無い（関数本体の grep）
    - authenticator の所属は anon・authenticated・service_role の3つ。修正前の改ざんの跡は0行（割り当て 46 件・種目 130 件を読めたうえで）。`supabase_migrations.schema_migrations` に `20261123000100`
    - ヘッダーの確認のうち、余分な INSERT / UPDATE の列権限を探す部分は `information_schema.column_privileges` を使う。MCP の読み取り専用ユーザー（`supabase_read_only_user`）からは他のロールの権限が見えないので、余分な権限があっても0行になる（実際は9列ある authenticated の UPDATE が0件と出た）。`has_column_privilege` / `has_table_privilege` で書き直して確認した。SQL エディタ（postgres）なら元の SQL でも見える。migration 末尾の検査は `has_*_privilege` なので影響なし（lessons）
  - [ ] 実際の利用での確認（未確認）: Mobile でセルフガイドのプランの種目の完了・セットの記録・プランの完了・スキップ・日付の変更、Web で割り当ての作成・編集・削除・種目の記録・セッションの削除ができること。本番の Web（main）は service_role で書くので、ガードの影響を受けない（service_role の権限とトリガーの素通しは確認済み）。Mobile は API リプレイで確認済み。本番では、適用後の顧客の書き込み（種目の `completed_at` など）が入っているかを読み取りで確かめられる。壊れたときの戻し方は migration ヘッダーの「緊急時の戻し方」（列の追加 → トリガーの停止 → 全部戻す の順。全部戻すと anon の書き込みまで戻り、穴がすべて開く）
  - [ ] （フォローアップ候補）`workout_plans` / `workout_exercises` などほかの表に残る anon の書き込み権限（cat7 1-B の残り）/ 両表の TRUNCATE の剥奪
- [x] **5.12 本番 Web（main）の API Route に 5.5 の認証が入っていなかった**（2026-11-23、5.11 のレビューで発見）— main 向けの hotfix #124 でマージ・本番デプロイ済み（2026-11-26）。ログインしての確認もオーナーが済ませた（2026-11-28、問題なし）。残りはフォローアップ（下）
  - 事実（発見時）: Vercel の本番は main（f895ac5、2026-04-26）から作られる。5.5（2026-07-13）と 5.9 は develop にしか無い。origin/main の `fit-connect/src/app/api` の route.ts 24 本のうち 20 本が、認証なしで supabaseAdmin（service_role。RLS も 5.8・5.11 の DB のガードも通らない）を使う（grep による判定）: client-notes, client-notes/[id], line/webhook, messages/edit, messages/send, ticket-subscriptions, ticket-subscriptions/[id], ticket-templates, ticket-templates/[id], tickets, tickets/[id], tickets/all, tickets/issue, trainer-schedules, trainers/create, workout-assignment-exercises/[id], workout-assignments, workout-assignments/[id], workout-plans, workout-plans/[id]。#124 で調べ直すと、24 本すべてに認証が無かった（残りの4本のうち `clients/[client_id]`・`trainers/[id]`・`push-subscriptions` は helper を通して service_role を使い、`push-notify` は `PUSH_API_KEY` が未設定だと認証なしで Web Push を中継する）
  - 確度（発見時）: コードを読んだだけ（本番の Web には要求を送っていない）。修正後の本番での確認は下
  - 影響（例）: `GET /api/tickets/all?trainerId=` はログインなしで、そのトレーナーの顧客の client_id・名前・チケットを返す。trainers は本番のポリシー `trainers_select_all`（SELECT TO public USING (true)）で誰でも id を読めるので、trainerId は手に入る。`POST /api/messages/send` は body の trainerId / clientId を信じて送る。割り当て・種目・プランの API（workout-assignments の POST / workout-assignments/[id] の PATCH・DELETE / workout-assignment-exercises/[id] の PATCH / workout-plans/[id] の PUT・DELETE）では、5.11 が DB で塞いだのと同じ書き込み（trainer_note・started_at・セッション型の結果・削除・他トレーナーの顧客への作成・プランの種別の変更）がログインなしでできる
  - 対応案: (A) main から hotfix ブランチを切り、5.5 のガード（`guards.ts` と各ルートの requireTrainer / trainerOwns*）と 5.9 を当てて main へ PR（推奨。develop を出す判断と切り離せる）(B) develop を main へリリース（課金画面などの判断と一緒）
  - オーナー決定（2026-11-23）: (A)。main から切ったブランチで修正し、main への PR までを別のセッションで用意する（マージと本番へのリリースはオーナー）
  - [x] hotfix（#124、ブランチ `fix/main-api-auth-hotfix`、main 向け。別のセッションが用意）: develop の `fit-connect/src/lib/api/guards.ts`・`lib/supabase/server.ts` を同じ中身で持ってきて、main の API Route 22 本に認証（ログインなしは 401）と所有検証（他人のもの・存在しないものは 404）を入れた。トレーナーはセッションから決め、画面が送る `trainerId` は使わない。5.9（顧客の編集は許可した8項目だけ）も入れた。使われていない `line/webhook`・`push-notify` は消した（develop も消してある）。画面・依存・migration は変えていない
    - 新規登録の `trainers/create` だけ develop の版と違う: main の新規登録画面は `signUp` の直後、まだセッションが無いうちにこの API を呼ぶ。develop の版（セッション必須）だと、メール確認が有効なとき、確認メールを別のブラウザで開いた人はトレーナーの行が作られず、同じブラウザで開いた人も名前がメールの `@` の前になる。hotfix の版は、セッションがあればそのユーザーの行を作る。body の `userId` がセッションのユーザーと違うとき（セッションが無い・別のトレーナーのセッションが残っている）だけ、そのユーザーが「Auth に実在する・メール未確認・作られて1時間以内・メールが一致する」なら、その行を作る（既存の行は上書きしない）
    - カルテの作成・編集が本番で 500 になっていた不具合も、同じ PR で直した（オーナーの判断で追加）: 本番の DB では 8.3① の migration `20260906000200` で `client_notes.session_number` を消していたが、main の API はこの列を書いていた（PostgREST の `PGRST204`）。API は `sessionNumber` を受け取っても DB へ送らない。画面の「セッション番号」の欄は残るが、保存されない（lessons）
  - [x] マージと本番デプロイ（オーナー）: 2026-11-26 14:50 JST にマージ。Vercel の本番デプロイ（`387ff69`）は 14:52 に成功（Claude が GitHub の Deployments API とコミットのステータスで確認。2026-11-28 も本番は `387ff69`）
  - [x] ログインなしの要求での確認（2026-11-26、Claude。本番のドメインへ、データが返らず書き込みもしない要求だけ）: `GET /api/tickets/all?trainerId=00000000-0000-0000-0000-000000000000` → 401 `{"error":"UNAUTHORIZED"}`（修正前のコードなら 200 を返す要求。これで新しいコードが動いていることを先に確かめてから POST を送った。lessons）/ `POST /api/messages/send`（body は `{}`）→ 401 / 消した `POST /api/line/webhook`・`GET /api/push-notify` → 404 / トップ・`/login` → 200
  - [x] ログインしての確認（オーナー。本番にテストログインは無い）— 2026-11-28 にオーナーが確認し、すべて問題なし（オーナーからの報告）: 顧客・カルテの閲覧と削除・チケット・メッセージ・スケジュール・プラン・設定が今までどおり動くこと / カルテの作成と編集（「セッション番号」に数字を入れた場合と空の場合。確かめたカルテは消す）/（できれば）テスト用のメールアドレスでの新規登録。手順は #124 の本文の「マージ後に本番で確かめること」
  - [ ] （フォローアップ）develop の新規登録を hotfix の版にそろえる: develop を main へ出す前に、#124 の `trainers/create` と、新規登録画面が `userId`・`email` も送る形を develop に入れる。develop の版（セッション必須で、画面は `{ name }` だけを送る）のまま出すと、本番の「Confirm email」が有効なら上の新規登録の問題が起きる（登録の直後に `UNAUTHORIZED` のアラートも出る）。本番の Confirm email の設定は未確認
  - [ ] （フォローアップ）develop を main へマージすると7本が衝突する（#124 で `git merge-tree` を使って確認）: `client-notes`・`client-notes/[id]`・`ticket-templates`・`ticket-templates/[id]`・`tickets`・`tickets/issue` の6本は develop の版を採る（5.5・5.9 とその後の develop の機能を含む）。`trainers/create` は develop の版をそのまま採らない（上）
  - [ ] （フォローアップ）#124 の QA で、小さな弱点が3つ見つかった（develop・本番とも未修正）。このリポジトリは公開なので、中身はオーナーへの報告にだけ書いた。直るまで、ここには「残っているか・直したか」だけを書く
  - [x] （フォローアップ・5.12 とは別の不具合）Web のワークアウトプランの作成・編集のフォーム（`fit-connect/src/components/workout/PlanFormModal.tsx`）で、任意の数値欄を空にすると保存されず、エラーも出ない（本番・develop とも。#124 の前から）。#124 の QA で推定時間と重量で確かめた（種目の回数もコードは同じ）。数値欄は `register(..., { valueAsNumber: true })` なので空欄は `NaN` になり、zod の `z.number().optional()` が通さない。エラーの表示はタイトル・種目名・種目の一覧にしか無い。値を入れれば保存できる — 修正（2026-11-28、#129 でマージ。ブランチ `fix/plan-form-empty-number`。develop だけで、本番〈main〉に出すかはオーナー判断）
    - 直し方: 数値欄は `setValueAs`（`fit-connect/src/lib/workout/planForm.ts` の `toOptionalNumber`）で、空欄を「値なし」にする。schema と API の本文の組み立ても同じファイルに出し、単体テスト（20 件）を付けた。空の推定時間・説明・回数・重量は null で送る（編集の PUT は undefined の列を更新しないので、編集で消した値が残っていた。説明も同じ）。セット数・回数・推定時間は整数だけ（DB は integer）。数値欄のエラーを各欄の下に出し、保存の API が失敗したらトーストを出す（モーダルは閉じない）。API・DB は変えていない
    - 確認: vitest 41 ファイル・661 件（新規 20 件）、tsc のエラー 0、lint の警告は修正前と同じ 6 件。ブラウザは隔離スタックに向けた dev server で確かめた（本番には書き込んでいない）: 修正前の版で、空欄のまま保存すると要求が送られずエラーも出ないことを再現 → 修正後は、作成（空欄のまま・値あり・2件目の種目が空）と編集（DB が null のまま保存・説明と推定時間と重量を消す）がどれも 200 で、DB は null。セット数の空・0・2.5 は欄の下にメッセージが出る（小数はブラウザの検証も送信を止める）。保存の失敗（推定時間に integer の範囲外の値）でトーストが出て、モーダルと入力が残る
    - [ ] （フォローアップ候補）回数を空にしたプランを割り当てると、`workout-assignments` の POST が `target_reps` に 0 を入れる（列は NOT NULL）ので、Web・Mobile に「3セット × 0回」と出るはず（コードを読んだだけ）。修正前は空欄で保存できなかったので、表に出にくかった
    - [ ] （フォローアップ候補）プランの保存の API は書き込みが2段で、途中で失敗するとデータが残る・消える（POST はプラン → 種目の順で、種目で失敗すると種目の無いプランが残る。PUT は種目を全部消してから入れ直すので、入れ直しで失敗すると種目が消える）
    - [ ] （フォローアップ候補）`valueAsNumber` の数値欄は他にもある（顧客の編集の年齢・身長・目標体重、セッションの時間）。どれも必須でエラーは出るが、空欄や DB の null のときは zod の英語の既定文言（received nan / null）になるはず（コードを読んだだけ）
- [x] **5.13 trainers を読める行と列を、役ごとに要る分だけにする**（2026-11-28。5.4 の作業で見つかった1点）— #138 でマージ（2026-11-28。ブランチ `fix/rls-baseline-followup`、migration `20261128000000_trainers_select_scope.sql`）。Web・Mobile のコードの変更は無い。2026-11-28 に本番へ適用（オーナーの指示で Claude が `supabase db push`。migration の最後の確認も本番で通った）。このリポジトリは公開なので、見つかったことの中身はオーナーへの報告にだけ書いた
  - 変更: SELECT のポリシーを3本に分けた（`trainers_select_anon`・`trainers_select_own`・`trainers_select_client_trainer`）。ログイン前（anon）が読めるのは、Mobile の登録に要る `id`・`name`・`profile_image_url` だけ。ログイン後は、トレーナーは自分の行、顧客は担当トレーナーの行（列は全部。Web と Mobile は `*` で読むため）。migration の最後に、権限とポリシーが想定どおりかを確かめ、違えば失敗させる（本番に、別の付与者の権限が残っていたときに気づくため）
  - 調べたこと（どの画面・処理が、どの役で、どの行・列を読むか）:
    - ログイン前: Mobile の登録（QR・招待コード）が、トレーナーの3列を id で引く（2026-02-01 以降の全部の版で同じ）
    - ログイン後: Web はトレーナー自身の行を `select('name')` と `select('*')` で（設定画面。develop・main とも）。Mobile は担当トレーナーの行を `select()`（= `*`）で（全部の版）。古い版は担当トレーナーのプランも読み、Realtime で担当トレーナーの行の更新を受け取る
    - `messages_guard_insert()`（SECURITY INVOKER）は、トレーナーが送るメッセージで、自分の行を探す
    - ほかに trainers を読む関数は SECURITY DEFINER、Edge Function と Web の API は service_role で、影響しない
    - Mobile はストアに出ていない。pubspec の版は 1.0.0+1 のままで、強制アップデートでは古いビルドを選べない
  - テスト: `supabase/tests/trainers_rls_test.sql`（新規。ポリシー・anon の列とテーブルの権限・役ごとの読み取りと更新）。`rls_baseline_test.sql` の許可リストを直した。手元で 23 本すべて成功。負の対照も、どれも狙った確認が FAIL
  - 確認（隔離スタックで、当てる前と後に同じ要求）: Web（develop・main）と Mobile（全部の版）が送る読み取りは、前も後も同じ結果。GraphQL と Realtime も、REST と同じ範囲に従う。トレーナーからのメッセージの送信も通る
  - [x] 本番への適用（2026-11-28。オーナーが「先に本番へ・Claude が実行」を選んだ）: ワークツリーに本番とのリンクの状態を写し、`env -u SUPABASE_ACCESS_TOKEN` で `migration list`（ローカルだけにあるのは 20261128000000 だけ）→ `db push --dry-run`（この1本だけ）→ `db push`。あとの `migration list` で、ローカル・本番とも 77 本。PR は本番に当ててから出した（lessons）
  - [x] 適用後の確認（2026-11-28、オーナー。問題なし）: Web の設定画面とダッシュボードが開くこと、Mobile のホームなどにトレーナーの名前と画像が出ること、新しい顧客の登録（QR・招待コード）でトレーナーが見つかること
  - [ ] （既知の残り）2026-08-29 より前の Mobile の版は、ログインしたまま（clients の行が無いまま）登録すると、トレーナーが見つからない（開発中の版だけ）
  - [ ] （フォローアップ候補）ログイン後に読める列を、さらに要る分だけにする（先に、Mobile と Web の設定画面を、列を指定して読む形に。Mobile は版を上げて強制アップデート）
  - [ ] （フォローアップ候補）ログイン前の登録の読み取りを、招待コードで引く形にする（統合判断5。バックログの「紹介コード」）。そのときに、Realtime の publication から trainers を外すことも考える（使うのは古い版の在席表示だけ）
  - [ ] （フォローアップ候補）authenticated に残る trainers の既定の権限（DELETE・TRUNCATE など）を外す（5.4 のフォローアップ候補とまとめて扱う）
- [x] **5.14 記録の表（体重・食事・運動）の書き込みのガード**（2026-11-29、10.2 の設計の調べもので発見）— 実装（ブランチ `fix/records-write-guard`、migration `20261205000000_records_write_guards.sql`）。#143 でマージ（2026-12-13）。Web・Mobile のコードの変更は無い。2026-12-06 に本番へ適用（オーナーの指示で Claude が `supabase db push`）
  - 変更: `weight_records`・`meal_records`・`exercise_records` に BEFORE INSERT / UPDATE / DELETE のトリガー（`records_guard_write()`、SECURITY INVOKER）を足し、顧客（authenticated）が書けるものを決めた（5.8・5.11 と同じ作り）
    - 足せるのは `source = 'manual'` の行（体重はヘルスケアの取り込みの `healthkit` も）。`message_id` は入れられない（メッセージから記録を作るのは `parse-message-tags`）
    - `recorded_at` は 31 日前から 10 分後まで（送らなければサーバーの時刻）。体重の `healthkit` の行だけ、上限は 1 日後（アプリがヘルスケアから読む範囲の終わりと同じ。その日の体重に 23:59 を付けるアプリがあるため。オーナー決定 2026-12-06）
    - `created_at`・`updated_at` はサーバーの時刻にする
    - 直せるのは `manual` の行（体重は `healthkit` の行も）の値の列と `recorded_at` だけ。消せるのは `manual` の行だけ
    - 拒否は 42501（HTTP 403）と固定のコード（`RECORDS_SOURCE_FORBIDDEN`・`RECORDS_MESSAGE_ID_FORBIDDEN`・`RECORDS_RECORDED_AT_OUT_OF_RANGE`・`RECORDS_UPDATE_FORBIDDEN`・`RECORDS_COLUMN_LOCKED`・`RECORDS_DELETE_FORBIDDEN`）。anon は3表に書けない（INSERT・UPDATE・DELETE の GRANT も外した）
    - 既存の行は、元のメッセージが本人の送ったメッセージを指す形にそろえる（本番では対象 0 件）
    - service_role（`parse-message-tags`・`delete-account`）と postgres は制限しない
  - 調べたこと（どの経路が3表に書くか）: Mobile はヘルスケア / Health Connect の体重の取り込みだけ（INSERT と、値が変わったときの UPDATE。ストアに残る古い版も同じ形）。各 repository の作成・更新・削除は画面から呼ばれていない（10.2 で使う）。Edge Function は service_role。Web は読むだけ。3表に書く SQL の関数は無い
  - テスト: `supabase/tests/records_write_guards_test.sql`（新規。確認 253 件）。隔離スタックで全部のテスト（24 本）が成功。負の対照（上限を 10 分に戻す・手入力にも 1 日を当てる）では、狙った確認が FAIL
  - 確認（隔離スタック）: アプリと同じ形の HTTP の要求 30 件が期待どおり（ヘルスケアの取り込み〈その日の 23:59 も〉、10.2 の形〈端末で決めた id・日時を送らない・過去の日時・同じ id の2回目・UPDATE・DELETE〉、メッセージからの記録）
  - [x] 本番への適用（2026-12-06。オーナーの指示で Claude が実行）: 当てる前に、既存の行のそろえる対象を読み取りで数えた（3表とも 0 件）。ワークツリーに本番とのリンクの状態を写し、`env -u SUPABASE_ACCESS_TOKEN` で `migration list`（ローカルだけにあるのは 20261205000000 だけ）→ `db push --dry-run`（この1本だけ）→ `db push`。写したリンクの状態は消した。当てたあと読み取りで、版の記録・関数の属性（SECURITY INVOKER・`search_path` 空）・3表のトリガー（有効、BEFORE の INSERT / UPDATE / DELETE）・権限（anon の書き込みは 0、SELECT は残る。authenticated・service_role の書き込みは 9/9）・元のメッセージを持つ行（96 件のまま）を確かめた
  - [ ] 適用後の確認（オーナー）: ヘルスケア / Health Connect の体重がアプリに取り込まれること、`#体重` などのメッセージから記録ができること

---

## フェーズ6: 収益化・リリース準備

**目的**: 「Proプランを売る手段が無い」「App Store 審査に通らない」状態を解消し、収益ゼロ→有にする
**詳細設計**: カタログ カテゴリ3 + 横断レビュー1-1節 / 規模: 合計 3〜4週

### タスク

- [x] **6.1 法務一式 + 同意フロー**（cat3 4-A、全ての前提）
  - [x] 利用規約・プライバシーポリシー・特商法表記ページ（Web）+ サインアップ時同意記録
    - 3ページ + `user_consents` テーブル（migration `20260711000000`）+ Web signup 同意チェック実装済み（2026/07/11）。事業者情報は【要記入】プレースホルダのまま、公開前に弁護士レビュー推奨
  - [x] 健康データのAI送信（外部API）に関する顧客側の明示同意の設計（横断レビュー1-6節）
  - [x] トレーナー＝個人情報取扱事業者 / FIT-CONNECT＝委託先の責任分界を規約に明記
    - 上記2件は規約・プライバシーポリシーの文面で対応済み。残っていた **Mobile側の同意UI（顧客の登録フロー）** はフェーズ3の 3.1 同意ダイアログ（`ai_processing` 同意を含む）として実装（2026/07/19、PR: feature/mobile-onboarding）
  - [ ] 3ページの本番への公開（2026-11-23 確認）: 3ページは本番の Web（main、2026-04-26）に無く、`https://fit-connect-xi.vercel.app/privacy`・`/terms` は 404（トップは 200）。そのため、アプリの設定・同意ダイアログ・Health Connect の権限画面（1.6）のプライバシーポリシー・利用規約のリンクは、本番では開けない。develop の3ページにも【要記入】が残っている（プライバシーポリシー 10・利用規約 7・特商法 11 か所）。公開には、【要記入】の中身・弁護士レビュー・main へ出す方法（develop のリリース、または main への hotfix）の判断が要る（オーナー）。Google Play・App Store の審査は、公開されたプライバシーポリシーが前提
- [ ] **6.2 アカウント削除 + Sign in with Apple**【App Store 審査ブロッカー】（横断レビュー1-1節）
  - [x] Mobile アプリ内からのアカウント削除（Guideline 5.1.1(v)）: auth 削除 + records/Storage 画像のカスケード削除 Edge Function
    - Edge Function `delete-account` 新設（JWT 自前検証・削除順序: clients DELETE(子は CASCADE) → messages DELETE → Storage ベストエフォート → auth.users 削除。設定画面から2段階確認で実行）
  - [x] Sign in with Apple 追加（Guideline 4.8。Google Sign-In があるため必須）
    - 実装済み・実機ログイン確認済み（2026/07/11、PR #68）
  - [ ] （関連）データエクスポート（個情法の開示請求対応）の方針決定
- [ ] **6.3 Stripe SaaS 課金**（cat3 1-A、トレーナーサブスク）
  - 価格確定（2026-07-12）: Free ¥0（顧客3人・AI月30回プール）/ Pro ¥2,980税込（〜10人）/ Business ¥6,980税込（〜30人）。14日Proトライアル（クレカ無し）・月額のみ・税込表示。レートリミット 10回/顧客/日 + 100回/顧客/月（超過時テキストのみ）。詳細: docs/tasks/2026-07-11-pro-pricing-proposal.md §8
  - [x] Stripe Checkout + Customer Portal + webhook（`subscription_plan` 自動更新）
    - PR: `feature/stripe-billing-core`（API Routes: checkout / portal / status / webhook 署名検証）。14日トライアルは DB 管理（`trial_ends_at`、Stripe 非関与）、`trainer_billing` テーブル新設、`subscription_plan` のクライアント改ざん穴もカラム権限で封鎖（2026/07/12）。テスト・本番切替はオーナーの Stripe セットアップ待ち（手順書: docs/tasks/2026-07-12-stripe-setup-guide.md）
  - [ ] Pro 降格時のモバイル側挙動の設計（AI機能・Pro データの扱い。横断レビュー1-8節）
  - [ ] Mobile 内では Pro 購入導線に言及しない（IAP 規約対応。表示は機能ゲートのみ。現状違反なしを確認済みだが継続ルールとして残す）
  - [x] `allow_promotion_codes` 有効化（将来の紹介コード cat3 5-A の受け皿）
    - Checkout Session 作成時に有効化済み（`feature/stripe-billing-core`、2026/07/12）
  - [x] 顧客数上限の enforcement（Free 3 / Pro 10 / Business 30。DB側ゲート + 超過時アップグレード誘導UI）【PR2スコープ】
    - DBトリガー enforce_client_limit + Web招待モーダルの誘導UI + Mobile登録エラーハンドリング（2026/07/12、PR: feature/plan-limits-enforcement）
  - [x] AIクォータ新値への書き換え（10回/顧客/日 + 100回/顧客/月 + Free 月30回プール、超過時テキストのみ）【PR2スコープ】
    - 10回/顧客/日 + 100回/顧客/月（超過時テキストのみ）+ Free月30回プール。Freeにも AI お試し開放、Mobile の AI ボタンゲートも開放（2026/07/12、同PR）
  - [ ] 特商法ページの価格記入（提供開始時）【PR2スコープ】
- [x] **6.4 LP + 料金ページ**（cat3 3-A = 既存フェーズ4 を包含。フェーズ4のタスクリストで管理）— フェーズ4として実装済み（2026/07/12）
- [ ] **6.5 支払記録・未払い管理**（cat3 2-A、チケット/月契約と金銭の接続。Stripe Connect 決済代行 cat3 2-B はバックログ）
  - [x] price_yen 追加（テンプレート/チケット）
  - [x] payments テーブル + RLS + RLSテスト
  - [x] 発行時・月契約発行時の支払予定自動生成（issue_recurring_tickets 改修）
  - [x] /tickets 支払いタブ（未払い一覧・消込）
  - [x] ダッシュボード売上・未収金カード
  - [ ] 領収書PDF（拡張1・後回し）
  - [ ] Stripe Connect 決済代行（cat3 2-B、バックログ）
  - 補足: overdue は cron を作らず due_date から UI 導出（2026/07/12 設計判断）。PR: feature/payment-records

---

## フェーズ7: 通知基盤統一

**目的**: フェーズ8以降の全通知系機能（リマインダー・アラート・一斉送信）の共通土台を1回だけ作る
**詳細設計**: 統合判断1 + カタログ cat6 1-D / 規模: 合計 1〜2週
**前提**: フェーズ5.2（fcm_token 追認）完了

### タスク

- [x] **7.1 通知配管の棚卸し・修理**（cat6 1-D）✅ 完了（2026/07/19）
  - [x] messages webhook payload の `receiver_type` 有無をリモートで確認（無ければ通知が skip されている）
  - [x] 死んでいる `/api/push-notify`（呼び出し元ゼロ確認済み）の廃止判断
  - 補足: receiver_type はリモート payload に含まれることを実測確認（2026/07/19）。ただし migrations 側の関数定義にドリフトがあり repair migration 20260719000000 で追認。/api/push-notify は呼び出し元ゼロを全数grepで確定 — 7.3 で削除実施（2026/07/19。web-push / @types/web-push 依存も除去）
- [x] **7.2 `device_tokens` テーブル + 移行**（統合判断1）✅ 完了（2026/07/19）
  - [x] `device_tokens` 新設 migration（user_type/platform 対応、UNIQUE(user_id, token)）✅ 完了（migration 20260719000100 + RLSテスト）
  - [x] Mobile: `clients.fcm_token` との両書き → 両読み → 新テーブルのみ の3段階移行 ✅ stage1（両書き）完了（両読み・新テーブル単独化は 7.3 以降で実施）
  - [x] トレーナーのトークン登録経路の新設（現状トレーナー通知は実質不達）✅ 完了（Web Push 購読の device_tokens 両書きで到達経路を確保。送信側の切替は 7.3）
- [x] **7.3 統一通知ディスパッチャ `_shared/push.ts`** ✅ 完了（2026/07/19）
  - [x] `parse-message-tags` 内のベタ書き FCM 送信（JWT生成含む）を切り出し
  - [x] Web Push 送出の統合（`push_subscriptions` → device_tokens(platform='web_push') 移行）※送信の有効化は Edge Functions への VAPID シークレット設定待ち（2026-10-04 登録。漏えいした鍵だったため作り直し済み（secrets の更新は 2026-10-04 18:17 JST。2026-10-12 に確認）。9.1 の push の項目を参照）（手順書: `2026-07-19-webpush-vapid-setup.md`）。未設定の間は Web Push はスキップされ Mobile FCM のみ送信
  - [x] `notification_preferences`（種別 opt-in/out + quiet hours）+ `notification_logs`（dedup_key 冪等）新設
  - [x] 通知設定センター UI（Mobile 設定画面 / Web 設定画面に各1箇所）※種別トグル（メッセージ受信 / 目標達成）のみ。quiet hours の UI は未実装（スキーマとディスパッチャ側は対応済み）
  - 補足: 死にコード `/api/push-notify` の削除もここで実施（2026/07/19）
- [x] **7.4 通知権限プライミング**（cat2 3-A の一部先行。オンボーディング＝フェーズ3と連動）✅ 完了（フェーズ3の 3.2 として実装済み。2026/07/19）

---

## フェーズ8: 不具合修正・顧客体験の底上げ

**目的**: 既存機能の壊れ・危険を直し、顧客が毎日開く理由を増やす
**詳細設計**: カタログ cat2 8-A / cat7 2-A / cat4 課題2・3 / 規模: 合計 2〜3週

### タスク

- [ ] **8.1 ワークアウト繰越の不具合修正**（cat2 8-A。唯一の「既存機能が壊れている」項目・最優先）
  - [x] リスケ時にプランが消える問題の設計整理（履歴保持 + 表示修正）✅ 完了（2026/07/10）
    - 根本原因は表示範囲の非対称（リスケ先は+30日先まで選べるが画面は期限切れ/今日/今週の3窓のみ描画）。Mobileワークアウト画面に「今後の予定」セクション（今日+1〜+30日のpending一覧、日付変更可）を追加し、リスケ時に status を pending へ復帰（auto-skip cronとのレース対策）、成功時スナックバー表示
    - original_date カラム追加・Web側修正は調査の結果不要と判断
  - [x] `auto-skip-workouts` の対象を self_guided プランに限定 + dry_run 対応（2026-09-12、ブランチ `fix/auto-skip-session-plans`）
    - 有効化前のリモート実測で、自動スキップ候補28件のうち19件が session 型（トレーナーが Web で記録するもの）だと判明。旧実装は plan_type で絞っておらず、未記録のセッションまで3日で skipped にしてしまうため修正
    - `workout_plans!inner(plan_type)` で候補を select → 100件ずつ update（`status='pending'` と `assigned_date < cutoff` を再確認し、select〜update 間の完了・日付変更を上書きしない）。body `{"dry_run": true}` で候補一覧のみ返す（省略時は実行＝cron の `{}` と互換）
    - ローカル検証済み（self/session × pending/completed/partial × 過去/境界/未来の7ケース、認証なし401、dry_run 無変更、空body・不正JSON・再実行の冪等性）
  - [x] 修正版をリモートにデプロイ → 本番 dry run で候補が self_guided のみであることを確認（2026-09-12: 候補9件すべて self_guided・assigned_date 2026-03-01〜03-21。session 型19件は対象外）
  - [x] cron `auto-skip-workouts` を有効化 ✅ オーナーが有効化（2026-09-12）。初回実行（2026-09-13 03:00 JST）で見込みどおり9件が skipped、対象の残りは0件を確認
  - [x] cron `cleanup-ai-images`（8.2）も有効化 ✅ オーナーが有効化（2026-09-12）。初回実行（2026-09-13 04:00 JST）は関数内の RPC が PostgREST の一時的な 504 で失敗し、削除0件・候補5件が残った（→ 8.4 で再試行を追加）
  - [ ] （拡張）スキップ前警告通知（cat2 8-B、フェーズ7完了後）
- [x] **8.2 Storage private 化 + 署名URL**（cat7 2-A）✅ 実装完了・リモート適用済み（2026-08-30、PR: feature/storage-private-signed-urls。設計: `2026-08-29-storage-private-plan.md`）
  - [x] URL/パス両対応ヘルパー（Web: `storagePaths.ts`(純関数) + `signedStorageUrls.ts`('use client') / Mobile: `shared/storage/` + `StorageImage`）→ 新規はパス保存 → **4バケット全て private 化** → 既存データ正規化（migration `20260829000200`。リモートで http 残存 0 件・Google 外部URL 2 件保全を実測確認）
  - [x] message-photos の INSERT ポリシー修正（自フォルダ限定）+ client-notes の全ポリシー再編（authenticated 全員が全フォルダ読み書き削除できた重大不備を当事者限定に）+ profile-images の DELETE 新設（migration `20260829000000`）
    - 注: ポリシーのサブクエリ内 `name` は必ず `objects.name` と修飾（clients.name に誤解決する実バグを RLS テスト `storage_policies_rls_test.sql` が検出・修正済み。lessons.md 参照）
  - [x] 強制アップデート機構（`app_config` 単一行テーブル + `lib/features/app_update/` + `AppUpdateGate`。fail-open 3秒タイムアウト。設定画面にバージョン表示追加。package_info_plus 導入）
  - [x] AI 画像 orphan cleanup（8-B: AI推定フローのキャンセル/戻る/dispose で未送信画像を即時削除・送信済みガード付き / 8-A: `find_orphan_ai_images()` + Edge Function `cleanup-ai-images`(dry_run 対応) + pg_cron 日次ジョブを **inactive 登録**。リモート dry-run 相当の SQL 検証で orphan 24件中5件のみ検出=誤検知なし）
  - [x] `estimate-meal-nutrition` を URL/パス両対応 + service_role 署名URL(600s)で Anthropic へ渡す方式に改修（private 化で AI 推定が壊れる問題の対処）。両 Edge Function デプロイ済み
  - [x] cleanup-ai-images cron の有効化 ✅ オーナーが有効化（2026-09-12）
  - [ ] （残・オーナー作業）App Store 公開後に `app_config.ios_store_url` 設定
  - [x] （QA）ログイン後の対話 QA — **オーナーが実機で確認済み・問題なし**（2026-08-30。起動/画像表示/新規アップロード/AI推定/オフライン復帰）。ヘッドレス検証: 全テスト(Web 122/Mobile 111)・next build・db reset・RLS テスト4本・シミュレータ起動確認
- [x] **8.3 Mobile セッション表示 + 前日リマインダー**（cat4 課題2・3。フェーズ7の最初の消費者）✅ 完了（2026-09-13 cron 有効化）
  - **スコープ分割（2026-09-06 オーナー決定）**: ①セッション表示を先行、②前日リマインダーは Vault シークレット未登録で本番発火しないため別 PR。設計: `2026-09-06-mobile-session-display-plan.md`
  - [x] ①ホームに次回セッションカード + セッション一覧画面（2026-09-06、PR: feature/mobile-session-display）
    - [x] `sessions` に顧客用 SELECT ポリシー追加（migration `20260906000000`、`USING (client_id = auth.uid())`）+ RLS テスト新設（本人のみ可視・他人不可・トレーナー回帰・anon 0行・顧客の書込拒否の5ケース）。リモート適用済み
      - 注: カタログ cat4 課題2 L813 のポリシー案 `SELECT id FROM clients` は **`clients` に `id` カラムが無く誤り**（正準は `client_id = auth.uid()`）
    - [x] Mobile `lib/features/sessions/` 新設（SessionModel + 日本語ステータスラベル（未知値フォールバック付き）/ Repository（今後・過去）/ @riverpod プロバイダ4本）
    - [x] `NextSessionCard`（データあり・当日強調・予定なし・ローディング・エラー+リトライの5状態。ホームの TrainerStatusCard 直後に挿入）+ `SessionsScreen`（今後/過去のセグメント切替）+ `SessionStatusBadge`
    - [x] 「変更を相談」→ メッセージ画面へ定型文付き遷移（既存 `editingMessageContent` の注入パターンを踏襲。消費後に draft を null に戻し再注入を防止）
    - [x] セッション⇔ノート連携: `client_notes.session_id` 新設（FK + 整合性トリガー）。過去セッションの行から共有ノートへ遷移（「ノート」チップ + chevron、ノート無しはタップ不可）
    - [x] トレーナー側の紐づけ導線（Web）: セッション「完了」保存 → そのままカルテ作成へ / セッション詳細の「カルテを書く」/ ノート作成・編集の「対象セッション」セレクト（完了・過去のみ、紐づき済みは「（カルテ作成済み）」表示）
    - [x] `session_number`（手入力の通し番号）は廃止（本番0件・自動採番は序数ドリフトが避けられないため）。カルテ一覧・詳細ではセッション日時を主行に表示
    - [x] ワークアウト実施画面（セッション中タブ）からの導線: 「完了として保存」→ 紐づく `sessions` も完了に更新（チケット消化を `completeSession()` に集約、条件付き UPDATE で二重消化を防止）→ カルテ作成をそのセッション選択済み・本文にトレーナーノートを流し込んで開く。完了バナーにも「カルテを書く」
  - [x] ②セッション前日リマインダー（2026-09-12、PR: feature/session-reminder。設計: `2026-09-12-session-reminder-plan.md`）
    - [x] MVP = 前日 20:00 JST に顧客へ push（cron `send-session-reminders` `0 11 * * *`、#84 の `apikey` 認証方式）。2時間前・トレーナー朝サマリ・時刻設定は拡張
    - [x] 対象抽出は SQL 関数 `find_sessions_for_reminder(target_date)`（SECURITY DEFINER・service_role 限定）。JST 暦日を範囲比較で判定し `idx_sessions_session_date` を使用。UTC 日付判定だと壊れる境界を SQL テストで固定
    - [x] 冪等化は `notification_logs.dedup_key = session_reminder:<session_id>:<対象日>`（統合判断どおり `sessions` に列を足さない。別日へのリスケは再送、同日内の時刻変更は再送しない）
    - [x] 通知種別 `session_reminder` を新設（`notification_preferences` CHECK 拡張 + `push.ts` 型 + Mobile の通知設定センターにトグル）。Web は変更なし（顧客宛のため）
    - [x] Edge Function は dry_run 省略時に送らない（push を伴うため安全側）。migration 20260913000000 + Function をリモート適用済み
    - [x] リモートで dry run → cron 有効化 ✅ オーナーが実施（2026-09-13、#85 マージ済み）。dry run の候補は1件（9/14 のセッション）。初回の本送信は 2026-09-13 20:00 JST
    - 初回の本送信（2026-09-13 20:00 JST）: 関数は正常に動いた（対象抽出の RPC が1回目に 504 → 8.4 の再試行で成功）が、**push は FCM が `401 Invalid APNs credential`（THIRD_PARTY_AUTH_ERROR）で拒否し未達**（notification_logs は failed / sent=0/1）。メッセージ通知も含め、FCM→APNs の配信は本番で一度も成功していない（sent 0件）
    - [ ] **（オーナー作業）Firebase Console に APNs 認証キー（.p8）を登録**: Apple Developer の Keys で APNs を有効にしたキーを作成 → Firebase Console > プロジェクトの設定 > Cloud Messaging > Apple アプリの構成（`com.fitconnect.fitConnectMobile`）に .p8・Key ID・Team ID を登録。登録後、Web からメッセージを送って実機に届くこと・notification_logs が sent になることを確認
    - 注: 通知タップでホームタブへ強制遷移しない（`onNotificationTap` は空実装のまま）。ホームの次回セッションカードは resume 時に再取得されるため MVP では省略
  - [x] （QA）ログイン後の対話 QA — **オーナーが Web・実機で確認済み・問題なし**（2026-09-10。セッション完了→カルテ作成→Mobile 過去タブからノート閲覧、ダークモード表示含む）
  - [x] （追補）ダークモード固定淡色背景の残件修正 — PR #82 で直したノート詳細ヘッダーと同型の残り4箇所（同意ダイアログ AI 枠 / ログインのメール送信カード / ヘルスケア同期エラー行 / 週間ミニカレンダー完了セル）+ MealSummaryCard。`successTint` / `dangerTint` を AppColorsExtension に追加、固定 `*100` 枠線も半透明オーバーレイ化、各対象に Dark プレビュー + ライト/ダーク背景色テスト追加（2026-09-12、ブランチ feature/dark-mode-tint-fixes、PR 作成済み・develop/1.0.0 向け）
- [x] **8.4 運用補強: cron の再試行 + sessions.memo の顧客非公開化** ✅ 完了（2026-09-22、#86 マージ）（2026-09-13 着手、ブランチ `fix/cron-retry-session-memo`。オーナー決定: 両方とも次の PR に同梱）
  - [x] cron 3関数（auto-skip-workouts / cleanup-ai-images / send-session-reminders）の DB・Storage 呼び出しに一時障害（status 0・5xx・例外）限定の再試行（`_shared/retry.ts`。最大3回、1秒→3秒、受付から40秒で打ち切り。GET は postgrest-js 内部の再試行を切って一本化）。push 送信は二重送信を避けるため対象外。**3関数ともリモートにデプロイ済み（2026-09-13）**
    - 発端: cleanup-ai-images の初回実行が RPC の 504（PostgREST の一時障害。SQL は 6.5ms）で失敗したが、cron の記録は succeeded のままで気づけなかった（lessons.md 参照）
    - ディスパッチャ `push.ts` も、宛先の読み取り（通知設定・device_tokens・fcm_token）だけ再試行。それでも読めなかったときは端末未登録（skipped / no_tokens）と区別して `failed / resolve_error` で記録し、同じ dedup_key で再度呼ばれたら送り直す（何も送っていない行だけ。条件付き UPDATE で1回に限る）。parse-message-tags は push.ts を同梱しているので、マージ後に再デプロイした（2026-09-22、v21）
  - [x] auto-skip-workouts / cleanup-ai-images の cron HTTP タイムアウトを60秒に（migration `20260913000200`。pg_net 既定5秒では再試行込みの応答が timed_out になり結果を確認できない）— リモート適用済み（2026-09-13、オーナー）
  - [x] `sessions.memo`（トレーナーの内輪メモ）が顧客から API 経由で読めた問題の解消（`000300`・`000400` ともリモート適用済み、2026-09-13、オーナー。適用後の SELECT で顧客用ポリシーが無いこと・`get_my_sessions` があることを確認）（本番の memo 記入は0件の段階で対処）: 返す列を許可リストで固定した SECURITY DEFINER 関数 `get_my_sessions`（migration `20260913000300`）+ 顧客用 SELECT ポリシー `sessions_client_select` の DROP（`20260913000400`）。Mobile のセッション一覧・共有ノートの取得を関数 + 別クエリの突き合わせに変更
    - **リモート適用の順序**: ① 000300 だけ適用（関数の追加のみで旧アプリは壊れない）→ ② 新しい Mobile ビルドを実機に入れて確認 → ③ 000400 を適用。000400 を先に当てると旧ビルドのセッション一覧が黙って空になる。`supabase db push` は未適用分を全部流すので、000300 だけ当てるときは 000400 を一時的に退避する

- [x] **8.5 顧客詳細の体重表示の取り違え・アバターの壊れた画像表示・レポートの当日漏れ** ✅ 完了（#93、2026-09-22 マージ）（2026-09-22 ユーザー報告・実装、ブランチ `fix/client-detail-weight-order-avatar`）
  - 報告: 顧客詳細の体重タブ「最近の記録」に最新の体重が出ない（本番の顧客は 27 件・8/7〜9/22 なのに 8/7〜8/11 が古い順に並び、8/7 に +0.3）/ ヘッダーのアバターが壊れた画像アイコン + alt テキストになる
  - 原因（体重）: `getWeightRecords` は作成時（f74561b）から一貫して古い順を返すが、0c16d3f（2026-03-08 顧客詳細 UI 刷新）で顧客一覧カード用の新しい順前提のロジック（getClientListMetrics）が流用され、`weightRecords[0]` を最新・`slice(0, 5)` を最新5件・`[i + 1]` を前回として扱っていた。8549e76（体重予測）も `weightRecords[0]` を現在体重に使用。影響: 最近の記録（最古5件・符号も逆）/ KPI 現在体重（63.6kg と表示、正しくは 67kg）/ KPI 月間変動（常に 0）/ 体重タブ・サマリータブの BMR・1ヶ月後予測・目標到達（最古の体重で計算）
  - 原因（アバター）: `ProfileAvatar` / `ClientCard` の next/image に onError が無く、読み込みに失敗すると壊れた画像アイコンのまま。値は Google のプロフィール写真 URL（lh3.googleusercontent.com）で、URL 自体は curl でも別ブラウザ（localhost:3000 起点を含む）でも 200 で読める。ユーザーのブラウザでだけ失敗する理由（403/429・拡張機能等）は未確定（DevTools の Network でステータス確認を依頼中）
  - 原因（レポート）: `getClientReportMetrics` / `getActivityHeatmapData` が timestamptz を `.lte('recorded_at', 'yyyy-MM-dd')` で絞っており、終了日 00:00 UTC（JST 9:00）以降の記録（今日の体重など）が漏れていた。個別分析ビューは UTC の日付文字列比較で終了日を丸ごと含めるため、2 つのビューが食い違っていた
  - [x] 並び順に依存しない純粋ヘルパー `src/lib/weight/weightRecordSelectors.ts`（latestWeightRecord / recentWeightRecordsWithChange / weightChangeSince / sortWeightRecordsChronologically。入力を変更しない）に置き換え: page.tsx の現在体重・月間変動、WeightTab の現在体重と最近の記録（新しい順・1つ古い記録との差）、SummaryTab の現在体重。`getWeightRecords` の順序は変えない（グラフ・レポート・CSV が古い順に依存）。WeightChart が props の配列をその場で sort していたのをコピーに変更
  - [x] アバター: ProfileAvatar / ClientCard に読み込み失敗時のイニシャル表示（URL が変われば再試行）と `referrerPolicy="no-referrer"`、失敗時はホスト名だけを console.warn（署名 URL のトークンを出さない）。StorageImg の referrerPolicy 既定も no-referrer に
  - [x] レポート: `.lt('recorded_at', exclusiveEndDate(endDate))`（`src/lib/report/recordedAtRange.ts`、UTC で翌日を計算）に変更し、概要の日数カウントも個別分析ビューと同じ UTC の日付（`recorded_at.split('T')[0]`）に統一
  - [x] テスト: weightRecordSelectors.test.ts（本番と同形の 27 件を古い順・新しい順・シャッフルで検証。8/7→8/8 の回帰ケース・-0・凍結配列・30日境界）/ recordedAtRange.test.ts（月末・年末・うるう年・不正値）。tsc 0 / vitest 24 files 350 tests / lint エラー 0（既存警告 6）/ next build 成功（公開 env はコマンドラインのダミー値）
  - [x] ブラウザ QA（worktree の dev server で、ユーザーが体重表示の修正を確認）→ PR #93（2026-09-22 マージ）
  - [ ] （フォローアップ候補）PostgREST の max-rows（1000）で切り捨てが起きうる取得: getWeightRecords（上限なし・古い順＝最新側が切れる）/ getClientReportMetrics の `.limit(10000)`（古い順）/ getClientListMetrics・getGoalProgress（全顧客分を1クエリ）/ レポートの食事・運動 `limit: 10000` / 顧客詳細の食事・運動 `limit: 100`（3ヶ月・過去月の集計が不足）。レポートのヒートマップはローカル日付、概要は UTC 日付で日付の数え方が異なる / 開始体重（clients.initial_weight）と「開始時からの変化量」が Web で未表示 / 外部 URL のアバター（Google 写真）を自前 Storage に取り込むか（hotlink 依存の解消）

- [x] **8.6 Web のビルドが Google Fonts の応答次第で落ちる不具合** ✅ 完了（#119、2026-11-14 マージ）（2026-11-14、ブランチ `fix/web-next-font-extensionless-url`）
  - 症状: Vercel のビルドが `src/app/layout.tsx` の `next/font` で `TypeError: Cannot read properties of null (reading '1')` になり、時々失敗する。Web に触れていない PR でも落ちる（#113 は 2026-11-07、#117 は 2026-11-14。#117 の53秒前の #116 は成功）
  - 原因: Next.js 15.5 の不具合（vercel/next.js#99114）。Google Fonts は時々フォントファイルの URL を拡張子なし（`fonts.gstatic.com/l/font?kit=…`）で返すが、`next/dist/compiled/@next/font/dist/google/loader.js` の122行目は URL の末尾に拡張子がある前提で読み、null に `[1]` をして落ちる。Noto Sans JP は4つの太さで約500ファイルを取り込むので当たりやすい。15.5 系は最新の 15.5.29 でも直っておらず、16.4 系で直っている
  - [x] pnpm の patch（`fit-connect/patches/next@15.5.12.patch` + `pnpm-workspace.yaml` の `patchedDependencies`）で 16.4 と同じ直し方を当てる: 拡張子を URL のパス → CSS の `format()` → woff2 の順で決める（`find-font-files-in-css.js` と `loader.js` の2ファイル）。Vercel も `packageManager` の pnpm 10.32.1 でインストールしていることをビルドログで確認
  - [x] 確認: 拡張子なしの URL を混ぜた偽の Google の応答で、パッチ前は Vercel と同じ場所（`loader.js:122:78`）で落ち、パッチ後は通る（実在の拡張子はそのまま）/ `pnpm install --frozen-lockfile`（作業コピーと空の場所の両方）/ `pnpm build` / 開発サーバーでフォントの読み込み（ダッシュボードで84書体・woff2 21件がすべて 200）
  - [x] #119 をマージ（2026-11-14）→ #113 を develop の上に載せ直して Vercel が成功。#119 のあとにビルドした PR（#113・#114・#115・#117・#118）はすべて成功
  - 注: next を 15.5.12 以外に上げると `ERR_PNPM_UNUSED_PATCH` で install が止まる。16.4 以降に上げるならパッチを消す。15.5 系の別の版なら `pnpm patch next@<版>` で作り直す（lessons.md）

- [x] **8.7 オフラインで起動するとログアウトされる不具合** ✅ 完了（#114、2026-11-23 マージ。10.1 の作業中に見つけ、別のセッションで修正）
  - 原因: `currentClientProvider` が clients の取得の失敗（オフライン・5xx）も「行が無い」と同じ `null` にしていて、`app.dart` がそれを残ったセッションとみなしてサインアウトしていた。トークンが期限切れのまま起動したときの `AuthRetryableFetchException` も未処理で、セッションがあるのにウェルカム画面を出していた
  - [x] 取得の失敗ではサインアウトせず、全画面の再試行の画面（`ClientLoadErrorView`。再試行・前面への復帰・15秒ごとに取り直す。逃げ道のログアウトは確認付き）を出す。行が無いときのサインアウトは従来どおり。テストを57件追加（修正前の `app.dart` では、起動時の画面切り替えのテスト14件のうち11件が失敗）
- [x] **8.8 ログに個人情報を出さない** ✅ 完了（#118、2026-11-23 マージ）
  - デバッグログ（`print` / `debugPrint`）に、メールを含む `User` オブジェクト・取得した trainers の行・FCM トークン・通知のタイトル（送信者の氏名）が出ていた。id・有無・種類だけを出すようにした（id はデバッグに要るので残す）
  - [x] #114 と合わせて、iOS シミュレータのログで個人情報の出力が0件になることを確認（#118 の PR）。体重の値のログ・エラーの `$e` は範囲外
- [x] **8.9 メッセージの送信に失敗すると入力が消える・連打で二重に送られる不具合**（2026-11-29、10.2 の調べもので発見）— ✅ 完了（#139、2026-12-05 マージ）。Mobile だけ（DB の変更は無い。SQL テストを1件足した）
  - 事実: 送信に失敗しても、メッセージ画面が例外を握りつぶすので、入力エリアは送れたと思って本文・写真を消していた（記録のタグも失われる）。AI 推定つきの送信も、フォームと推定が消えていた。写真が無い送信には送信中の印が無く、遅い回線で連打すると2通（タグなら記録も2つ）になった。送信と写真のアップロードに時間切れが無かった。写真の一部が上がらないと、その写真を黙って落として送っていた
  - オーナー決定（2026-11-29）: 10.2 の前に、小さな PR で直す
  - 直し方:
    - 送信の失敗はメッセージ画面から入力エリアへそのまま投げ、入力エリアが知らせを1つだけ出す。本文・写真・タグの入力例・返信先・AI 推定の確認画面（直した値ごと）を残す。編集の保存の失敗も同じ
    - 知らせはスナックバーではなく、入力行のすぐ上の `FcInlineNotice.error`（「× 閉じる」つき。時間では消えない）。スナックバーはキーボードの上で入力行と送信ボタンを約4秒覆い、すぐに送り直せなかった（QA で発見）
    - `FcInlineNotice`（DS の部品）は、文字を大きくしたら（本文の拡大後が 1.5 倍を超えたら）操作を本文の下に回す（最大の文字で本文が1行5文字ほどに細くなっていた。ふだんの大きさの見た目は変わらない）
    - 送信中の印は、写真の有無にかかわらず送信の全体（写真のアップロードからメッセージの登録まで）にかける。送信中は送信を受け付けず、下書きを変える操作も止める。送信中の部分をタップしてもキーボードを閉じない
    - 記録フォーム（体重・食事・運動）を開く・閉じると、入力行の包みの型が変わって入力欄が作り直され、キーボードは閉じるのにフォーカスだけが残っていた（この PR の前から。あとで入力欄を押すと「すべてを選択」が出た）。入力行を、会話でもフォームでも同じ型・同じ GlobalKey の包みにし、フォームを開くときは入力欄のフォーカスをはっきり外してキーボードを閉じる（フォームの上の部分がキーボードに押し上げられて隠れないように）
    - 登録は 20 秒、写真は1枚 60 秒で打ち切る。写真が1枚でも上がらなければ送らない。上がった写真は送り直しで使い回す
    - メッセージの id は端末で決める（UUID v4。下書きの中身が同じ間は同じ id）。前の試行が実は届いていたら、送り直しは主キーの重複（23505 / `messages_pkey`）になるので、その行を読み直して送れた扱いにする。10.1 のリマインダーと 10.3 の連続の先取りは、送れたときだけ1通に1回
    - DB は端末で決めた `messages.id` をそのまま保存する（`messages_guard_insert` は id に触らない）。`column_write_guards_test.sql` に f1b（端末で決めた id のまま保存され、同じ id の2回目は 23505 / `messages_pkey`）を足して固定した
  - 確認:
    - `fvm flutter test` 1814 → 1885 件 PASS、`fvm flutter analyze` は触ったファイルで 0 件（全体 28 件はすべて既存）。SQL テスト 23 本すべて成功
    - iOS シミュレータ（iPhone 18 Pro）を隔離スタックに向けて確認（本番には送っていない）: 通常の送信・連打（遅い回線でも1通）・失敗（kong を止める）・応答なし（kong を pause。20 秒で知らせ、unpause で届いていた最初の送信は、送り直しで重複しない）・写真の失敗（storage を止める）・体重のタグ・編集の失敗・5つのタブ・Realtime。入力行の上の知らせ（キーボードを開いたまま押し直せる・閉じる・ダーク・最大の文字で「閉じる」が本文の下）、記録フォームを開くとキーボードが閉じてフォーム全体が見え、あとで入力欄を押せばふつうに開く
  - [ ] （10.4 で扱う）時間切れのあとに実は届いていた送信は、送り直すまでチャットに出ない（同じ本文で送り直せば重複しない。本文を直すと別の id で2通になる）。送信待ちの状態を持つ 10.4 で扱う
  - [ ] （フォローアップ候補）AI 推定のときに一部の写真が上がらないと、残りで推定して、上がらなかった写真は送られない（設計書 `2026-05-09-task-2.3-image-meal-estimation-design.md` §5 どおり）。外した写真・送らなかった下書きの写真は Storage に残る（定期の削除は `ai/` の下だけ）
  - [ ] （フォローアップ候補）トレーニングの完了の `#運動:完了` の送信の失敗は、ログに出るだけ（`workout_screen.dart`）。完了そのものは割り当てに残る
- [x] **8.10 記録の日付の範囲が日本時間の 9:00 で区切られる不具合**（2026-11-29、10.2 の設計の調べもので発見。Mobile のタスク表の 2026-10-04 の「別タスクの候補」1 と同じもの）— ✅ 完了（#140、2026-12-06 マージ）。Mobile だけ（DB の変更は無い）
  - 事実: 体重・食事・運動の repository が、期間の始まり・カレンダーの範囲・今日の件数・今週の件数を、時差の無い文字列（ローカルの `DateTime` の `toIso8601String()`）で送っていた。DB（`timestamptz`）は時差の無い文字列を UTC として読むので、日本時間の端末では範囲の境目が 9:00 になっていた
    - 「今日の食事」とホームの「今日のまとめ」の食事の回数に、0:00〜8:59 の記録（9時前の朝食など）が入らない
    - 「今週」「今月」の始まりが月曜・1日の 9:00 になり、カレンダーの各日も 9:00 で区切られる（体重・食事・運動のタブ、ホームの今週の運動）
    - 書き込みも同じ形だった: 食事・運動の作成・更新（今は画面から呼ばれていない）、目標を変えた時刻 `goal_set_at`（今はどの画面も表示していない）、メッセージの編集の `edited_at`（DB の `messages_guard_update` がサーバーの時刻で上書きするので影響は無かった）。体重の作成・更新（手入力・ヘルスケア）は前から UTC で送っていた
  - オーナー決定（2026-12-05）: 10.2 の前に、小さな PR で直す
  - 直し方:
    - 範囲と日時は `toUtc().toIso8601String()`（末尾が `Z`）で送る。範囲の境目は今までどおり端末のローカルの 0:00 で、それを UTC に直して比べる
    - 今日・今週の件数は半開区間 `[始まり, 次の始まり)` にする。次の始まりは `DateTime(年, 月, 日 + 1)`・`日 + 7` で作る（`add(Duration(days: 1))` は夏時間のある地域で1時間ずれる）。カレンダーの範囲（終わりが 23:59:59）は `lte` のまま
    - `goal_deadline`（date の列）は日付だけなのでそのまま
  - 確認:
    - `fvm flutter test` 1885 → 1910 件 PASS（体重・食事・運動・目標・メッセージの repository のテストを追加。送る値の末尾が `Z` であることと範囲の境目を確かめる）、`fvm flutter analyze` は 28 件のまま（すべて既存）。8.11 のブランチと合わせても 1925 件 PASS
    - iOS シミュレータ（iPhone 18 Pro）を隔離スタックに向けて確認（本番には触れていない）。境目の前後に記録を置いたデータで、ホームの食事 2回（直す前は 1回）・今週の運動 2日（直す前は 1日）、今日の食事は 7:30 と 12:10 だけ（前日の 23:30 は入らない）、食事の今週の一覧 5件とカレンダー、体重の今週 4件・今月 3件、運動の今週 2回・550 kcal、5つのタブ。直す前のコードに戻すと、同じデータでずれが出ることも確かめた
- [x] **8.11 運動のタブでワークアウトの完了が二重に数えられる不具合**（2026-11-29、10.2 の設計の調べもので発見）— ✅ 完了（#141、2026-12-06 マージ）。Mobile だけ（DB・Edge Function の変更は無い）
  - 事実: プランを完了すると、書き込みが2つ起きる
    - アプリが割り当て（`workout_assignments`）を completed にし、トレーナーへ完了報告（本文「本日のワークアウトプラン「…」を達成しました！」、タグ `#運動:完了`）を送る
    - サーバーの関数（`parse-message-tags`）が、完了報告から運動の記録（`exercise_records`。種類は「その他」、`source = message`、消費 kcal も本文から取る）を作る
    - 運動のタブは運動の記録と完了した割り当ての両方を並べるので、同じ1回が「プランの完了」と「その他」（完了報告の本文がそのまま出る）の2件になり、合計の回数と消費 kcal も2回分になっていた
  - オーナー決定（2026-12-05）: 10.2 の前に、小さな PR で直す
  - 直し方:
    - 運動の記録を読むとき、元のメッセージのタグと本文も取る（`message_id` から `messages(tags, content)` を embed。`ExerciseRecord.sourceMessage`）
    - 運動のタブは、完了報告から作られた記録を一覧・合計・カレンダー・種類の絞り込みから除く。完了した割り当て（プランの完了）の1件だけが残る
    - 完了報告の見分け方（`isWorkoutCompletionMessage`）: 完了のタグ（`messages.tags` の `#運動:完了`、または 2026-02 より前の形の本文の先頭の `#運動:完了`）があり、かつ本文が「本日のワークアウトプラン」で始まる。タグだけでは決めない（メッセージ画面のタグの付け方は、`#運動` と「完了」を含む本文なら、手で送った記録〈例:「#運動:筋トレ スクワット完了」〉にも `#運動:完了` を付けるため）
  - 確認:
    - `fvm flutter test` 1885 → 1900 件 PASS（見分け方 5 件、repository が元のメッセージを読むこと 3 件、運動のタブ 7 件）、`fvm flutter analyze` は 28 件のまま（すべて既存）。8.10 のブランチと合わせても 1925 件 PASS
    - iOS シミュレータ（iPhone 18 Pro）を隔離スタックに向けて確認（本番には触れていない）。隔離スタックの Vault に送信先を入れ、サーバーの関数も動かした。過去の完了（12/2）は「プランの完了」1件だけが出る。アプリで今日のプランを完了すると、サーバーの関数が運動の記録を作ったうえで、運動のタブには「プランの完了」1件だけが出る（今週 3回・650 kcal）。手で送った `#運動` のメッセージ（ストレッチ 15分）の記録は「その他・メッセージから」のまま出る。直す前のコードに戻すと、同じデータで今週 6回・1,000 kcal になり、完了報告の本文が「その他」として並ぶ（完了の2回がそれぞれ2件に数えられる）ことも確かめた。記録タブのサマリ（運動の集計は無い）・ホーム・メッセージ・設定・5つのタブも確認。ホームの「運動 N日」が記録の件数を日として数えるのは既存の問題（Mobile のタスク表の「別タスクの候補」2）で、今回は変えていない
  - 分かっている限界: トレーナーがプランを消すと、割り当ても一緒に消える（`workout_assignments.plan_id` は ON DELETE CASCADE）。完了報告から作られた運動の記録は残るが、運動のタブには出なくなる（記録の連続とホームの運動の数には入ったまま）。直す前は「その他」の1件として出ていた
  - [x] （フォローアップ候補）Web の顧客詳細の運動タブ（`fit-connect/src/app/(user_console)/clients/[client_id]/_components/ExerciseTab.tsx`）も、運動の記録と割り当てを足しているので、完了報告から作られた記録の分だけ、合計の回数と消費カロリーが二重になる — 8.12（#142）で対応（2026-12-06）
  - [ ] （フォローアップ候補）Mobile の使われていない provider（`exerciseTypeCounts`・`weeklyExerciseData`・`exerciseRecordCounts`・`exerciseTotalCalories`）は運動の記録の行をそのまま数える。使うときは同じ見分け方で除く
  - [ ] （フォローアップ候補）`supabase/migrations/20261123000000_record_streak.sql` の説明の「完了しても exercise_records は作られない」は誤り（完了報告から作られる）。連続は日で数え、アプリが完了できるのは self_guided のプランだけなので、結果は変わらない
- [x] **8.12 Web の顧客詳細の運動タブでワークアウトの完了が二重に数えられる不具合**（2026-12-05、8.11 の作業で発見）— ✅ 完了（#142、2026-12-06 マージ）。Web だけ（DB・Edge Function・Mobile の変更は無い）
  - 事実: 8.11 と同じ二重が Web にもあった。顧客がアプリでプランを完了すると、割り当て（`workout_assignments`）が completed になり、完了報告（タグ `#運動:完了`）からサーバーの関数（`parse-message-tags`）が運動の記録（種類は「その他」）も作る。顧客詳細の運動タブ（`fit-connect/src/app/(user_console)/clients/[client_id]/_components/ExerciseTab.tsx`）は運動の記録と割り当ての両方を一覧・合計・週と月のカレンダーに並べるので、同じ1回が「プラン」と「自由記録 その他」（完了報告の本文がそのまま出る）の2件になり、運動数と消費カロリーも2回分になっていた
  - 調べた範囲: 運動の記録と割り当てを合わせて見せるのは運動タブだけ。ダッシュボード・顧客一覧・レポートの集計（`fit-connect/src/lib/supabase/` の `getRecordStats`・`getDailyRecordTrend` など）は記録の行を数えるだけで割り当てを足さず、サマリーの「最近の活動」も記録だけを並べるので、変えていない
  - 直し方:
    - 顧客詳細は運動の記録を読むとき、元のメッセージのタグと本文も取る（`getExerciseRecords` の `withSourceMessage`。`source_message:messages(tags, content)` を embed。レポート画面などほかの呼び出しは今までどおり）
    - 完了報告の見分け方は Mobile（8.11）と同じ決まり（`fit-connect/src/lib/workout/workoutCompletionMessage.ts` の `isWorkoutCompletionMessage`。完了のタグがあり、かつ本文が「本日のワークアウトプラン」で始まる。タグだけでは決めない）
    - 運動タブは、完了報告から作られた記録のうち、同じ日（ローカル時刻。割り当ての `assigned_date`、または `finished_at` の日）のプランがタブに読み込まれているものを、一覧・合計・週と月のカレンダーから除く（`fit-connect/src/lib/workout/exerciseTabRecords.ts`）。割り当ての状態は見ない（完了報告はプランを完了したときにしか送られず、あとで状態が変わっても同じプランのため）
    - Mobile と違って、常には除かない。Web の運動タブは割り当てを直近30日（`getClientAssignments`）しか読まないのに、運動の記録は日付によらず最新100件を読むので、常に除くと、30日より前の月の完了と、プランを消した（割り当ては CASCADE で消える）日の完了がタブから消える。そういう日は記録の1件として残す
  - 確認:
    - 単体テスト 661 → 685 件 PASS（見分け方 7 件・運動タブに並べる記録の選び方 17 件。新しいテストは UTC−11〜UTC+14 のタイムゾーンでも PASS）、型検査 0 件、lint は警告 6 件のまま（すべて既存）
    - 隔離スタックで確認（本番には触れていない）。今日の分は、顧客のテストユーザーのトークンで REST から割り当ての完了と2通のメッセージ（完了報告と、手で送った `#運動:筋トレ スクワット完了 30分 150kcal`）を書き、トリガー → pg_net → ローカルの Edge Function が記録を作る本物の経路を通した。過去の分（期限を過ぎて完了した日・30日より前の月・プランを消した日）は postgres で同じ値を入れた
    - 内蔵ブラウザで、今日は「プラン」の完了1件と手で送った記録（タグは `#運動:完了` だが、自由記録のまま出る）だけになった（運動数 3 → 2、消費 710 → 430 kcal）。今週は 10 → 7 回・2,050 → 1,250 kcal、12月のカレンダーも期限を過ぎて完了した日（12/3）を含めて二重が消えた。10月（30日より前）と11月（プランを消した）の完了は、記録の1件として残る。直す前のコードに戻すと、同じデータで上の二重の値になることも確かめた
  - 分かっている限界: 完了とメッセージの送信の日付がまたぐと、その記録は除かれない（二重のまま）。同じ日に完了報告が2件あり、片方のプランだけを消すと、2件とも除かれる
---

## フェーズ9: トレーナー介入機能

**目的**: 「データが見られる」から「見に行くきっかけがある」へ。トレーナー価値の核
**詳細設計**: カタログ cat1 1-A / 2-A / 規模: 合計 2〜3週
**前提**: フェーズ7（通知基盤）完了
**実装計画（確定版）**: `docs/tasks/2026-09-13-trainer-intervention-plan.md`（2026-09-13）。PR1 = 9.1 MVP（`feature/client-alerts`）→ PR2 = 9.2 MVP（`feature/daily-triage`）
**オーナー決定（2026-09-13）**: ① 記録開始前は登録から2週間以内だけ出し、それ以外とアプリ未登録は人数だけ ② データが届いた日は日付だけ見せ、プライバシーポリシーに1文足す ③ cron 失敗監視ジョブはトレーナー向け push と一緒に作る（→ 2026-10-04 オーナー決定で、push（朝のまとめ）の PR には含めず直後の PR で作る）④ 9.2 の消し込み（返信不要）は入れない。トレーナー向け push は VAPID（オーナー保留）待ちのため 9.1・9.2 の MVP では送らなかった（→ 2026-10-04 に VAPID が Edge Functions に登録され、9.1 の拡張として設計・実装した。設計書 `docs/superpowers/specs/2026-10-04-trainer-alert-push-design.md`、9.1 の項目を参照）

### タスク

- [ ] **9.1 異常検知エンジン**（cat1 1-A: 日次バッチ + `alerts` テーブル）— **MVP 完了**（#88 マージ、2026-09-22）。拡張③ 睡眠悪化は実装済み（2026-10-03、下記）。カロリー超過・閾値のトレーナー設定は未着手。push は PR1（#97、2026-10-04）・PR2 朝のまとめ（#108、2026-10-12）・メッセージ通知のクリックで会話を開く（#109、2026-10-12）とも Supabase 側をリリース済みで、2026-10-18 に朝のまとめがオーナーの Chrome に届くことを確認（下記）。Web は develop の Preview で確認し、main へのリリースはオーナー作業待ち（下記）
  - [x] MVP リリース（2026-09-22）: migration 3本をリモート適用（オーナー）→ Advisor で新関数に警告なし → dry run（監視対象0名・検知0件）と30日バックテスト（新規2件/30日、いずれも記録・同期なし、体重急変0件）→ 初回手動実行（opened 0）→ cron `detect-client-alerts` 有効化（毎朝 06:00 JST）
  - PR1（#88）でプライバシーポリシーの利用目的に「同期状況（データが最後に届いた日）を担当トレーナーに表示する」旨を1項目追加。これに合わせて**最終更新日と同意バージョンを 2026-09-22 に更新**（オーナー決定 2026-09-22。Web `CONSENT_VERSION` と Mobile `ConsentRepository.consentVersion` を同時に変更）。既存の顧客はアプリ更新後の起動時に同意画面が再表示され、同意すると `user_consents` に新バージョンの3行が入る。トレーナー（Web）は新規登録時のみ記録するため、既存トレーナーへの再同意画面は無い
  - [ ] 検知ルール: 体重急変・記録途絶 ✅（MVP）/ 睡眠悪化 ✅（2026-10-03）/ カロリー超過・閾値のトレーナー設定は拡張
  - [x] 拡張③ 睡眠悪化 `sleep_decline`（2026-10-03、ブランチ `feature/sleep-decline-alert`。設計: `docs/superpowers/specs/2026-10-03-sleep-decline-alert-design.md`、計画: `docs/superpowers/plans/2026-10-03-sleep-decline-alert.md`）: 直近7日と前の7日の睡眠時間の中央値を比べて1時間以上短い、または直近の目覚め評価の平均が1.5未満で「注意」。到着遅れで睡眠時間が足りない日は解消しない。migration `20261003000000`（ドリフトガード + 末尾の権限検査）+ SQL テスト。Web は「今日の対応」に「睡眠の悪化」を出し、睡眠タブと `sleep:7d` の引用付きメッセージへの導線。Mobile 変更なし
  - [x] ✅ オーナーがリモート適用（2026-10-03）。当時の手順 → **オーナー作業**: develop へマージ後、`supabase migration list --linked` と `supabase db push --dry-run` で未適用が `20261003000000` の1本だけであることを確かめてから `supabase db push`（06:00 JST の直前は避ける）。適用後の確認と翌朝の確認は `docs/tasks/2026-07-10-cron-vault-setup.md` §5-10
  - [x] HealthKit 同期ラグの誤検知対策: 途絶判定を「最終アプリ起動」と分離（横断レビュー1-7節）✅ サーバー時刻の到着日で判定（Mobile の heartbeat は拡張）
  - [ ] トレーナーへの通知はディスパッチャ経由（実効経路が LINE/トレーナーモード導入前なら Web 内バッジ中心）— Web 内バッジは ✅（MVP）。push は朝のまとめ1通（2026-10-04 設計、設計書 `docs/superpowers/specs/2026-10-04-trainer-alert-push-design.md`）で、PR1（#97）・PR2（#108）とも Supabase 側をリリース済み・Web は develop の Preview で確認（下記）。トレーナーの Web Push は VAPID だけで動き、APNs とは無関係（Firebase の APNs 認証キーは顧客の Mobile 宛の FCM だけに要る。8.3 のオーナー作業）。VAPID は 2026-10-04 に Edge Functions へ登録し、PUBLIC リポジトリに載っていた鍵と同じだったため作り直し済み（secrets の更新は 2026-10-04 18:17 JST。DIGEST が漏えいした鍵と違うことを 2026-10-12 に確認。下記）
  - [x] ✅ 漏えいした VAPID の鍵の作り直し（オーナー）: Edge Functions の secrets を 2026-10-04 18:17 JST に更新。`supabase secrets list` の DIGEST（SHA-256）が、旧手順書に載っていた漏えいした鍵（公開鍵・秘密鍵とも）と違うことを Claude が 2026-10-12 に確認。Vercel の **Preview** の `NEXT_PUBLIC_VAPID_PUBLIC_KEY` は新しい公開鍵（10/12 の手順0 が `sent=1/1` になった＝push サービスが署名を受け付けた＝対になっている）。Vercel に残っていた `VAPID_PRIVATE_KEY` はオーナーが削除（2026-10-12）。**Production の `NEXT_PUBLIC_VAPID_PUBLIC_KEY` は未確認**（main へのリリース時に確かめる）。当時の手順 → **オーナー作業（PR1 の Web リリースと手順0 の前に）**: 漏えいした VAPID の鍵の作り直し。手順は `docs/tasks/2026-07-19-webpush-vapid-setup.md` の「鍵を変えるときの順序」（新しい鍵を作って控える → Edge Functions の secrets → Vercel の NEXT_PUBLIC_VAPID_PUBLIC_KEY を変えて再デプロイ → タブの再読み込み → 手順0）。Vercel に残る VAPID_PRIVATE_KEY も消す。トレーナーの web_push 購読が0件のうちなら誰にも影響しない
  - [x] PR1 Web Push の土台（ブランチ `feature/web-push-foundation`、計画 `docs/superpowers/plans/2026-10-04-web-push-foundation.md`）— #97 でマージ（2026-10-04）: push.ts の宛先を user_type で絞る / 設定画面を開いたときの購読の登録し直しと古い鍵の購読の解除・失敗の表示 / 購読は最後に登録したトレーナー1人のもの。DB 変更なし
    - [x] ✅ PR1 のリリース（オーナー。2026-10-04〜12）。**Web は main ではなく develop の Preview で確認した**（下記）。当時の手順 → **オーナー作業（PR1 のリリース。順序どおり）**: 鍵の作り直し（上）→ 2関数の再デプロイ（parse-message-tags・send-session-reminders）→ Web → 手順0（`docs/tasks/2026-07-19-webpush-vapid-setup.md`）→ メッセージ通知の回帰の確認（設計書 §11.1）
      - 2関数の deploy: 2026-10-04 18:10 JST（#97 のマージの 9 分後）。中身が #97 の版と全ファイル一致することを Claude が 10/12 に確認
      - Web: **main へは出していない**。オーナー決定（2026-10-12）: Vercel の本番は main から作られ、最後の本番デプロイは 2026-04-26（develop の push はすべて Preview）。main へ出すと develop の 63 コミット（`fit-connect/src` の 222 ファイル。課金画面・特商法・「今日の対応」など）が丸ごと出るため、Web Push は develop の Preview（Vercel 認証で保護。ブランチ固定 URL `https://fit-connect-git-develop-100-hoshiyuu0320s-projects.vercel.app`）で確認する
      - 手順0（Preview、2026-10-12）: テストトレーナー（177f5a74…）で Preview の設定画面からプッシュ通知をオン（21:34 JST に `device_tokens` の web_push 行）→ Claude が iOS シミュレータの検証用クライアント testclinet（fcc102e8…）から「プッシュテスト」を送信（22:37 JST）→ `notification_logs` が `sent`（`sent=1/1`）。22:45 の再送で、オーナーの Chrome に通知が表示され、クリックで Preview の `/message` が開くことを確認（当時は会話未選択で開くのが仕様。#109 で改善）
      - 回帰の確認（2026-10-12 22:38）: テストトレーナー → testclinet のメッセージ通知は `partial`（`sent=1/2 failed=1`。Android に届き、iPhone は FCM→APNs の既知の不達。従来どおり）
  - [x] PR2 朝のまとめ（ブランチ `feature/trainer-alert-push`）— 実装済み・#108 でマージ（2026-10-12）。リリース済み（2026-10-12 に migration 適用・deploy・cron 有効化。2026-10-18 に初めての朝のまとめがオーナーの Chrome に届き、成功条件の実機確認が完了。下記）。Web は develop の Preview で確認（main へのリリースは下の「残り」）
    - [x] 実装: migration `20261004000000_client_alert_push.sql` 1本（`notification_preferences.kind` の CHECK に `client_alert` を追加 + cron `notify-trainer-alerts`（`10 21 * * *` = 06:10 JST）を無効で登録 + 末尾で最終形を検査）/ Edge Function `notify-trainer-alerts` 新設（D の自動チェックの成功を確かめ、`surfaced_on = D` の open のアラートをトレーナーごとに顧客の最重大度で数えて1通。dedup キー `client_alert_digest:<trainer_id>:<D>`、TTL 12時間、`dry_run` 省略時は送らない、`trainer_id` で1人に絞れる。`config.toml` で verify_jwt = false）/ `_shared/client_alert_digest.ts`（純関数）・`_shared/web_push_options.ts`（`buildWebPushOptions`。timeout 10秒・TTL）・`_shared/push.ts`（種別 `client_alert`・`ttlSeconds`）/ Web: `public/sw.js`（`data.url` を自分のオリジンのパスに正規化・tag を種別ごと（朝のまとめは日ごと）・`renotify`・古い日付のまとめを閉じる・クリックで同じパスのタブを前面に出して `notification-clicked` を送る・`skipWaiting`）、通知設定に「アラート（朝のまとめ）」（`notificationKinds.ts`）、「今日の対応」の理由に「今朝」の目印（`surfacedToday.ts`）、`notification-clicked` で一覧とバッジを取り直す。Mobile 変更なし
    - [x] 検証: Deno 単体テスト 26 件（`_shared` 全体 59 件）PASS・`deno check` PASS / 隔離スタックで `supabase/tests` 18 本 PASS。負の対照（cron の body を `+ 1`・UTC の日付・`dry_run` true・timeout 30000 に変える／ジョブを有効で登録する・CHECK を2本にする・CHECK から `client_alert` を外す）でそれぞれ FAIL することを確認 / 設計書 §10.4 の通しの確認（自己署名の HTTPS 受け口 + ホストの Deno で関数を動かす）を全項目 / Web は vitest 39 ファイル 604 件・tsc・next lint・next build PASS。First Load は /settings 207→207 kB・/dashboard 327→328 kB / 隔離スタック + 内蔵ブラウザで画面確認（「今朝」の目印・`notification-clicked` での取り直し・通知設定の保存と読み込み）
    - 設計書から変えた点: (1) `push.ts` で Web Push に `https.Agent({ keepAlive: false })` を渡す（ホストの Deno 2.9.6 の `node:https` で、使い回した keep-alive 接続の上で timeout になると、'error' を出さずに新しい接続で送り直し、その送り直しには timeout が掛からず、ログ行が `pending` のまま残ったため。Supabase の Edge Runtime で同じことが起きるかは未確認だが、害は無い。メッセージ通知の Web Push にも効く。2026-10-18 追記: Edge Runtime でも agent 付きの Web Push 送信が動くことは確認できた（notify-trainer-alerts の 10/18 `sent=1/1`・parse-message-tags v28 のメッセージ通知の `sent=1/1`）。keep-alive の黙った再送そのものが Edge Runtime で起きるかは未確認のまま）(2) `trainer_id` を小文字にそろえる (3) outcome の集計を純関数 `summarizeOutcome`（と `classifySkipDetail`・`emptyOutcome`。tag は `digestTag`）に切り出す (4) アラートの読み取りは keyset（`id` 順に、前のページの最後の `id` より後ろを 1000 件ずつ）(5) 未来日の 400 の文言は `target_date must not be later than today (JST <今日>)` (6) Web: `notificationClicked.ts` を新設して TriageSection と layout で共有。「今朝」の判定の now は、アラートの取得に成功した時点（`alertsLoadedAt`）。`SW_VERSION = '2026-10-04.client-alert-1'`
    - [x] ✅ リリース（オーナー。2026-10-12〜18、記録は下）。順序はオーナー向け手順書で組み替えた: develop には PR2 の Web（通知設定の `client_alert` のトグル。migration で CHECK を広げないと保存が失敗する）も入っているため、送信を伴わない migration を Preview で触る前に当てた。Web は main ではなく develop の Preview で確認（main へのリリースは下の「残り」）。当時の手順 → **オーナー作業（リリース。設計書 §11.2 の順序どおり）**: PR を develop へマージ → develop から `supabase migration list --linked` と `supabase db push --dry-run` で未適用が `20261004000000` の1本だけであることを確かめて `supabase db push` → `supabase functions deploy notify-trainer-alerts` → dry run（SQL エディタから `net.http_post`。`timeout_milliseconds := 60000`）→ Web を main へリリース → 1人に絞った本送信（`trainer_id` を付ける）→ cron 有効化 → 翌朝の確認（12:10 JST まで。`status_code = 200` だけで判断しない）。SQL は `docs/tasks/2026-07-10-cron-vault-setup.md` §6
      - migration `20261004000000`: 2026-10-12 にリモート適用。Claude が確認: CHECK が4種別、cron `notify-trainer-alerts` が `10 21 * * *` で無効のまま登録、command も正しい（JST の今日・`dry_run` false・timeout 60000）
      - deploy: `supabase functions deploy notify-trainer-alerts` は 2026-10-12 22:49 JST（version 1、ACTIVE、verify_jwt = false）。中身は #108 の版と一致（PR2 の push.ts＝`https.Agent({ keepAlive: false })` を渡す版）
      - dry run（2026-10-12 22:51 JST、request 143）: 200・`timed_out` false・`dryRun: true`・`targetDate: 2026-10-12`・`detectionReady: true`・`trainerCount: 0`・`alreadyLogged: 0`・`digests: []`
      - 1人に絞った本送信（設計書 §11.2 手順7）は飛ばした（本番に未対応のアラートが 0 件で対象日が無いため）
      - cron の有効化: 2026-10-12（Claude が `active = true`・`10 21 * * *` を確認）
      - 翌朝 2026-10-13 06:10: 200・`dryRun: false`・`detectionReady: true`・`trainerCount: 0`・outcome すべて 0（新しいアラートが無い日の正しい結果）。10/13〜10/18 は 06:00 の `detect-client-alerts`・06:10 の `notify-trainer-alerts` とも毎日 succeeded
      - 10/16: 06:00 に testclinet の記録途絶（注意）が出た（Claude の見積もりどおり）が、06:10 のテストトレーナー宛ては `skipped` / `no_tokens`。10/12 23:52 JST にオーナー自身のトレーナーアカウント（cc4da4d6…）がプッシュ通知をオンにし、テストトレーナーの購読が残っていなかったため（同じブラウザ・同じオリジンでは購読は後から登録したトレーナーのもの＝設計書 §7.6 の仕様どおり）
      - 10/18: 06:00 にオーナーのアカウントの顧客1名に記録途絶（注意）→ 06:10 に「今日の対応があります / 新しく注意 1名」を `sent`（`sent=1/1`）。オーナーの Chrome に通知が表示され、「今日の対応」に「今朝」の目印が付くことをオーナーが確認（**成功条件の実機確認が完了**）
  - [ ] メッセージ通知のクリックで、その顧客の会話を開く（ブランチ `feature/message-notification-open-chat`、設計 `docs/superpowers/specs/2026-10-12-message-notification-open-chat-design.md`。10-04 の設計書 §14 の拡張）— 実装済み・#109 でマージ（2026-10-12 23:41 JST）。parse-message-tags の deploy は済み（v28、2026-10-12 23:44 JST）。Preview での確認（設計書 §6）が済んだかは未確認
    - 背景: 2026-10-12 の本番確認で、顧客→トレーナーのメッセージ通知をクリックすると `/message` が会話を選ばないまま開くと分かった（data に URL が無く、sw.js が既定の `/message` にする）
    - [x] 実装: Edge `parse-message-tags` が、送信者が顧客で宛先がトレーナーのときだけ data に `url: '/message?clientId=<顧客の client_id>'` を足す（純関数 `_shared/message_notification.ts`。値はすべて文字列。顧客宛て（Mobile 向け）と目標達成は変えない）/ Web: `subscribeNotificationClicked` が url を渡し、メッセージ画面が `notification-clicked` の url を見て選び直す（`src/lib/message/notificationOpen.ts`）。書きかけ（入力欄の文字・添付画像・返信先・記録の引用・編集中・送信中）があれば切り替えず、ヘッダーの下に案内と「〇〇さんの会話を開く」を出す（`NotificationHoldNotice.tsx`。オーナー決定 2026-10-12）。sw.js は変更なし（クエリを残した url を前面に出したタブへ送り、タブが無ければ `openWindow('/message?clientId=…')`）。tag は会話ごとに分けない（オーナー決定）。DB・Mobile 変更なし
    - [x] 検証: Deno 単体テスト 7 件（`_shared` 全体 66 件）PASS・`deno check` PASS / vitest 40 ファイル 641 件（`sw.test.ts` +5・`notificationClicked.test.ts` +5・`notificationOpen.test.ts` 新規 27）・tsc・next lint・next build PASS。First Load は /message 324→325 kB・/settings 207→207 kB・/dashboard 328→328 kB / 隔離スタックの通し（自己署名の HTTPS 受け口で復号）で、顧客→トレーナーの通知に `url`（その顧客の client_id）が付き、トレーナー→顧客の通知には付かないこと、`notification_logs` が2行とも `sent=1/1` / 隔離スタック + 内蔵ブラウザで `notification-clicked` を模して確認: 書きかけ無しは切り替わる（URL は変えない）・書きかけ（文字・返信先）ありは切り替えず案内・案内の「開く」と ×・別の顧客の通知で案内が置き換わる・表示中の顧客／`/message` だけ／一覧に無い UUID は何もしない・空白だけの入力は書きかけにしない・`?clientId=` で開く経路・サイドバーのバッジの取り直し。細いチャット欄（ウィンドウ幅 1024px で 272px）で案内の文言が押しつぶされたので、ボタンが次の行に回るように直した
    - [x] ✅ マージと deploy（オーナー）: #109 は 2026-10-12 23:41 JST にマージ。parse-message-tags は 10/12 23:44 JST に version 28 として deploy され、中身（index.ts と `_shared` 6本）が #109 の版（cb72da9）と完全一致することを Claude が 10/18 に確認。10/12 23:52〜23:53 にオーナーのアカウント宛てのメッセージ通知が3件 `sent=1/1`。当時の手順 → **オーナー作業**: PR を develop へマージ → `supabase functions deploy parse-message-tags`（本番は v27 = 2026-10-04 の版。develop から出すと PR2 の `push.ts`（timeout 10 秒・keep-alive しない agent・種別 `client_alert`・`ttlSeconds`）も一緒に載る）→ `supabase functions list` で更新時刻を確かめる → develop の Preview で確認（下）
    - [ ] **オーナー作業**: develop の Preview で確認（メッセージ画面のタブ無し・タブあり・書きかけあり。設計書 §6）。済んだかは未確認（2026-10-18 時点）。本番の Web（main）は古い sw.js なので、クリック先は今と同じ `/message`（退行しない）
  - [ ] **オーナー作業（残り）: Web の main へのリリース** — 2026-10-12 時点で develop の 63 コミット（`fit-connect/src` の 222 ファイル。課金画面・特商法・「今日の対応」など）が一緒に出るので、課金画面を出す判断・Stripe の環境変数・Production の `NEXT_PUBLIC_VAPID_PUBLIC_KEY` の確認を一緒に行う。それまで朝のまとめ・メッセージ通知のブラウザ通知が届くのは Preview で購読したブラウザだけ（本番の Web は 4 月版で、新しい経路の購読を作れない）。（2026-11-28 追記）2026-11-26 から main には develop に無い hotfix #124（5.12）のコミットがある。develop を main へマージすると7本が衝突し、`trainers/create` は develop の版をそのまま採れない（5.12 のフォローアップ）
- [x] **9.2 デイリートリアージ**（cat1 2-A: 優先度スコア付き「今日対応すべきクライアント」）— **MVP 完了**（#91 マージ、2026-09-22。migration `20260922200000` リモート適用済み。計画書「PR2」節）
  - [x] 未返信 RPC `get_unreplied_clients_for_trainer()`（migration `20260922200000`、SECURITY INVOKER・引数なし・戻り列の許可リスト）+ SQL テスト（13本目）。返信はトレーナーとして送ったものだけ、未来・無限の日時は数えない
  - [x] Web: 「今日の対応」に未返信を合流（チップ「未返信 N時間・M件」・「返信する」・スコア順・部分失敗はその部分だけエラー表示・見出しのヘルプと取得時刻）、バッジはアラートと未返信の顧客の和集合、/message で返信後にバッジを取り直す
  - [x] （オーナー）Web の動作確認 → マージ → `supabase db push`（2026-09-22 適用済み）。残る確認: 返信して行が消える・バッジが減ること（オーナー確認待ち。2026-10-18 時点で未実施。develop の Preview でできる）
  - [x] ダッシュボードに統合、alerts テーブルを消費
- [x] **9.3 記録→指導動線**（cat1 6-A。旧「睡眠→指導動線」）— **MVP 完了**（#95、2026-10-03 マージ。Mobile で引用付きメッセージが平文のまま表示されることをオーナーが確認。設計: `fit-connect/docs/superpowers/specs/2026-09-23-record-coaching-flow-design.md`）
  - [x] メッセージ画面の記録サイドパネル: 記録カード（体重・食事・運動・達成）に「返信で触れる」→ 既存の返信機構（`reply_to_message_id`）。Mobile 変更なし
  - [x] 顧客詳細 → メッセージ: 睡眠（直近7日）カードの「メッセージで触れる」（`/message?clientId=…&record=sleep:7d`）と睡眠タブの記録行（`record=sleep:YYYY-MM-DD`）。メッセージ画面が睡眠の要約を取り消し可能な引用チップにし、送信時に本文の先頭へ平文で付ける（`【睡眠 9/22(火)】4時間12分・目覚め: だるい`）。`messages.metadata` は使わない
  - [x] 純関数 + テスト: `summarizeRecentSleep`（SummaryTab から切り出し）/ `sleepQuote` / `recordQuoteRef` / `composeMessageContent`
  - [ ] 拡張1: `SleepChart` / `WeightChart` のデータ点クリック → `recordQuoteHref`
  - [ ] 拡張2: `metadata.record_ref` + Mobile のカード描画（統合判断7-1 のレジストリ文書 `docs/architecture/message-metadata-registry.md` の新設が前提）
  - [x] 9.1 の睡眠悪化アラートの行から `sleep:7d` の引用リンクへ接続（2026-10-03、`feature/sleep-decline-alert`。睡眠悪化が先頭の理由で未返信が無い行の「メッセージ」と、行の詳細のリンク（理由の順番・未返信の有無を問わない））

---

## フェーズ10: リテンション機能

**目的**: 顧客の記録習慣を作る（記録率はトレーナーの指導品質に直結）
**詳細設計**: カタログ cat2 1-A / 4-A / 2-A / 規模: 合計 2〜3週
**前提**: フェーズ7（通知基盤）完了

### タスク

- [ ] **10.1 ローカル記録リマインダー**（cat2 1-A: zonedSchedule。時間帯設定・記録済みならスキップ）— 実装・QA 済み（2026-11-08、ブランチ `feature/local-record-reminder`、設計 `docs/superpowers/specs/2026-11-07-local-record-reminder-design.md`）。#113 でマージ（2026-11-14）。残りは下の未確認の1点とアプリの更新（オーナー）
  - [x] 汎用記録リマインダー（時刻・記録種類選択式。旧・夕食リマインダー〈2026-08-10 削除〉の再設計として実装）。オーナー決定（2026-11-07）: ① 5項目で固定（体重・朝食・昼食・夕食・運動〈プランがある日だけ〉。それぞれにオン・オフと時刻）② 通知を押すと記録する場所を開く（体重・食事はメッセージ画面をタグ入りで、運動はプラン画面）
  - [x] 実装（Mobile だけ。DB・Edge Functions・Web は変更なし）: 設定画面の「通知」に「記録のリマインダー」の行とサブ画面（時刻は `CupertinoDatePicker`、24時間・5分刻み）、設定は端末にアカウントごとに保存（既定はすべてオフ）、日本時間で7日分を1回きりの通知として予約（ID は日付で決める。差分だけ予約し直す）、今日すでに記録した項目は今日の分を止める（DB の記録と、送ったタグからの推定）、運動は未完了のセルフガイドのプランがある日だけ、通知の許可（オンにするときに求め、拒否なら「設定を開く」の案内）、通知を押すと上に重なった画面を閉じてタブを切り替える（同意・強制アップデートなど閉じられない画面は残す）、ログアウト・自動のサインアウトで予約を全部消す、Android は起動時に全件を予約し直す（強制停止で OS のアラームが消えても FLN の保存に残るため）。iOS は AppDelegate で通知センターの delegate を設定（ローカル通知のタップを受けるため）、Android は manifest に予約通知の receiver と `RECEIVE_BOOT_COMPLETED`
  - [x] 検証: `fvm flutter test` 1616 件 PASS（開始時 1458 件）、`fvm flutter analyze` は今回触ったファイルで 0 件（全体 28 件はすべて既存）。観点別のコードレビュー（重大 0・中 1・軽微 3 を修正）。iOS シミュレータ（iPhone 18 Pro / iOS 27）: 設定画面・時刻の選択・許可ダイアログ・指定時刻の通知・押すとタグ入りのメッセージ画面（起動中・上に画面が重なっているとき・終了後）・日付をまたぐ予約・拒否時の案内と復帰・ログアウトで全消去・ダークモード・全タブ。Android エミュレータ（Android 17）: 許可ダイアログ・通知・押すとタグ入りのメッセージ画面（起動中・プロセス終了後）・強制停止後に開くと全件を予約し直す（OS のアラーム 0件 → 13件）
  - [ ] 未確認: 「記録を送ったら今日の分が止まる」の実機確認（テストアカウントからメッセージを送って本番に記録を作る必要があるため、単体テストだけで確認）。Android は設定した時刻から最大1時間遅れて届くことがある（厳密でないアラームの配信の幅。設計書 §4・§12-11）
  - [ ] オーナー作業: Mobile のアプリの更新（TestFlight / ストア）。DB・サーバーの作業は無い
- [ ] **10.2 記録タブからの直接記録（クイック記録）**（cat2 4-A）— 実装・QA 済み（2026-12-06、ブランチ `feature/quick-record`、設計 `docs/superpowers/specs/2026-11-29-quick-record-design.md`、計画 `docs/superpowers/plans/2026-12-06-quick-record.md`）。#144 でマージ（2026-12-13）。DB の書き込みのガードは 5.14（#143、本番適用済み）。残りはアプリの更新（オーナー）
  - [x] Outbox（cat7 7-A）との方式調停（横断レビュー1-8節）: オーナー決定（2026-11-29）= 記録タブから記録の表へ直接書く。「トレーナーにも送る」をオンにしたときだけ、今までどおりタグ付きのメッセージで送る（直接書くのとメッセージの両方はしない）。2026-05-31 の「記録画面は閲覧専用・記録はメッセージ経由」の決定を変える。先に 8.9（送信の不具合）を直す
    - 調べたこと（2026-11-29）: 顧客は記録の4つの表に自分の行を直接書ける（RLS・権限は今のままでよい。睡眠・ヘルスケア・目覚めの評価は今も直接書いている）。メッセージ経由の記録の時刻は、サーバーが受け取った時刻（5.8 のガードが `created_at` を決める）なので、メッセージの送信待ちでは記録の時刻がずれる。トレーナーへの通知・未読・チャットの記録カード・返信はメッセージからだけ作られる（直接書いた記録は、Web の顧客の記録のタブとダッシュボードには出る）。記録の表には、顧客の書き込みの列のガード（5.8・5.11 のような）がまだ無い（10.2 の設計で扱う）
  - [x] オーナー決定（2026-12-05）: 設計 §3 の D1〜D8 はすべて推奨（A）。先に 5.14・8.10・8.11 を直す（8.12 も）
  - [x] Mobile（`lib/features/quick_record/` と、記録タブの体重・食事・運動）
    - 各タブの上に「体重を記録」「食事を記録」「運動を記録」、空の状態は「記録する」。押すとボトムシート
    - シート: 体重（kg、小数1桁、20〜300、メモ）／食事（区分・内容・写真3枚まで・「AI で推定」→ 確認で合計を直して記録）／運動（筋トレ・有酸素、内容、時間、消費カロリー）。日時は「今」か過去7日の日時。「トレーナーにも送る」をオンにすると、今までどおりタグ付きのメッセージで送る（直接は書かない。日時を選んだときは送れない）
    - 書き込み（`lib/shared/data/record_write.dart`）: 端末で決めた id で記録の表へ直接書く（source = manual）。「今」は `recorded_at` を送らずサーバーの `now()`、選んだ日時は UTC で送る。20 秒で時間切れ、主キーの重複（23505）は読み直して成功に。失敗はシートの中に出し、入力を残す。保存中は閉じられない
    - 手入力の行だけ押せて、同じシートで編集（変えた列だけ送る。5.14 で直せる列）・削除（確認のあと。食事は写真も消す）。メッセージ・ヘルスケアからの行は「メッセージから」「ヘルスケアから」のラベルで押せない
    - リマインダー（10.1）の通知を押すと、体重・朝食・昼食・夕食は記録タブのそのシートを開く（D7。食事は通知の区分で）。運動はプラン画面のまま。入力の途中のシートがあれば何もしない
    - シートの空いたところを押す・中身をドラッグするとキーボードを閉じる（iOS の数字のキーボードには「完了」が無い。QA で発見して直した）
  - [x] Web（2か所）: 顧客詳細の体重のタブの「最近の記録」で、メモの先頭の数字と kg を消すのをメッセージ由来の行だけに（手入力の「2回目」が「回目」にならない）／会話の記録ログが空のときの文言を「メッセージで記録を送ると、ここに表示されます」に
  - [x] 検証: `fvm flutter test` 2425 件 PASS（開始時 1925 件）、`fvm flutter analyze` は全体 28 件で開始時と同じ（すべて既存）。Web は単体テスト 685 → 689 件 PASS、型検査 0 件
    - iOS シミュレータ（iPhone 18 Pro / iOS 27、隔離スタックに 5.14 を当てた状態）: 体重・食事・運動の作成・送る・編集・削除・日時（過去7日）・検証の文言・AI 推定（スタブ）と失敗・写真の追加と外す（ストレージから消える）・失敗（kong を止める → 入力が残り、もう一度で1件だけ）・保存中は閉じられない・大きな文字（約2倍）とダーク・チャットの体重のタグのフォーム・ホームの集計と連続・数字を入れたあとキーボードを閉じて記録する（直したあと）。リマインダーの通知から夕食のシートが開く（起動中・終了後）
    - Android エミュレータ（Android 17）: 戻るボタン（入力が無ければ閉じる・あれば破棄の確認。キーボードが出ていれば先にキーボードを閉じる）・体重の記録・食事（写真なし）の記録・リマインダーの通知から夕食のシートが開く（バックグラウンドで上に開いていたリマインダー設定の画面を閉じてから）
    - Web（内蔵ブラウザ、隔離スタック）: 体重のタブの最近の記録（手入力の「2回目」がそのまま、メッセージ由来は「65.2kg qasend」→「qasend」）、会話の記録ログの空の文言
  - [ ] オーナー作業: Mobile のアプリの更新（TestFlight / ストア）。PR のマージは済み（#144、2026-12-13）。DB・サーバーの作業は無い（5.14 で済み）
  - 別タスクの候補（今回は直していない）:
    - ホームの「メッセージから記録できます」の類の案内と、サマリのタブの「メッセージから記録する」は今のまま（計画の判断 10）
    - チャットのタグの判定（`parseMessageTags`）は本文のどこかの「朝食」などで区分を決めるので、`#食事:夕食 朝食の残り` が朝食になる（既存。記録のシートから送るときは下書きからタグを作るので起きない）
    - Mobile の体重のタブで、メッセージ由来の行のメモに数字が残る（Web で直したのと同じ）
    - サーバーの関数がメッセージから作る運動の記録のメモに「20分」が残る
    - 筋トレ・有酸素の行に時間が出ない（既存）
    - 体重のタブだけ「体重を記録」の上の余白が 16（食事・運動は 32。既存の余白の差）
    - 運動のリマインダー（プラン画面を開く）は、入力の途中のシートが残っているとその下でタブが替わる
    - 食事の推定の確認の合計は丸めて出す。保存の失敗のあとに写真を外すと、上げた写真が残ることがある
    - 3つのシートの似た補助関数の共通化、`RecordDateTimeField.now` の置き場所
    - 機能の単位で record_reminders と quick_record が互いを import している（ファイルの循環は無い。`RecordKind` を shared へ移せば解ける）
    - ホームの「今日の食事」のカードは、その区分の最初の記録の時刻を出す
- [ ] **10.3 記録ストリーク表示**（cat2 2-A + マイルストーンバッジ 2-B）— 実装・QA 済み（2026-11-23、ブランチ `feature/record-streak`、設計 `docs/superpowers/specs/2026-11-23-record-streak-design.md`）。#121 でマージ（2026-11-23）。DB の関数は本番適用済み。残りはアプリの更新（オーナー）と下の未確認の1点
  - [x] オーナー決定（2026-11-23）: ① 数えるのは自分で付けた記録だけ（ヘルスケアから自動で入った体重・睡眠は数えない）② 出すのはホームだけ ③ 1日抜けたら0から（今日の分は今日が終わるまで切れない）④ マイルストーンバッジ（2-B）は今回入れない
  - [x] DB: 関数 `get_record_streak(p_client_id)`（migration `20261123000000`。SECURITY INVOKER で、見える範囲は RLS が決める。anon は実行できない）。「記録した日」は日本時間の日付で、体重（healthkit 以外）・食事・運動の `recorded_at`、睡眠（手入力か、目覚めの評価あり）の `recorded_date`、セルフガイドのプランの完了（`finished_at`）。返すのは (今日, 今日記録したか, 昨日までの連続日数)
    - SQL テスト `record_streak_test.sql`（59 の確認。各確認をセッションの時間帯 UTC・東京・UTC+14・UTC-12 で回す）。わざと壊した 28 通りのうち 27 通りでテストが落ちることを確認（残りの1つは結果が変わらない書き換え）。既存の SQL テスト 19 本もすべて通過
    - **本番適用済み**（2026-11-23。オーナーの依頼で Claude が `supabase db push`。migration list と dry run で未適用がこの1本だけであることを確かめてから適用し、関数の属性・権限・本体を読み取りで確認）
  - [x] Mobile: `lib/features/record_streak/`（取得・状態・送ったタグの先取り）と、ホームの「今日のまとめ」の先頭の「記録の連続」の行（押せない）
    - 今日記録済み「N 日・今日も記録しました」/ 続いている「N 日・今日記録すると N+1 日」/ 続いていない「これから・今日記録すると1日目」/ 読めないときは行を出さない
    - 読み直すのは、ホームに戻ったとき（自動破棄）・前面に戻ったとき・目覚めの評価のあと。記録になるタグをメッセージで送ったら、記録の作成を待たずに今日を記録済みとして見せる。タグの判定（`serverRecordTagPattern`）は 10.1 と共通にした
  - [x] 検証: `fvm flutter test` 1806 件 PASS（開始時 1719 件）、`fvm flutter analyze` は今回触ったファイルで 0 件（全体 28 件はすべて既存）
    - コードレビュー（重大 0・中 1・軽微 4。すべて対応。本番の関数に不具合なし）: 中 = 送ったタグの先取りが1日じゅう残り、記録にならなかったタグでも「今日も記録しました」と出続ける → 送ってから 60 秒だけ効かせ、日付はサーバーの送信時刻で決める形にした / 軽微 = 先取りの日付が端末の時計・読み直しの動きのコメントとテストの食い違い・目覚めの評価のあとの読み直しにテストが無い・「ワークアウトの完了で運動の記録はできない」という設計の前提の誤り（実際は `#運動:完了` のメッセージで運動の記録もできる。数え方には影響なし）
    - iOS シミュレータ（iPhone 18 Pro / iOS 27）: 本番の関数から「これから」→ ホームで目覚めの評価を付けると、ホームを離れずに「1 日・今日記録しました」/ `#体重 60kg` を送ると本番に message の体重の記録ができる / 行は押せない / ダークモード・特大の文字で折り返す
    - Android エミュレータ（Android 17）: 同じ表示。読み上げは「記録の連続、1日。今日記録しました」の1文で、押せない部品 / ダークモード・文字2倍 / 全タブ
  - [ ] 未確認: 「昨日まで続いていて今日まだ（N 日・今日記録すると N+1 日）」の実機の表示。昨日の記録を画面から作れないため、翌日に開けば確かめられる（テストとプレビューでは確認済み）
  - QA で作った本番の記録（テスト用クライアント、2026-11-23）: 今日の睡眠の目覚めの評価（まあまあ）、テスト用トレーナーへのメッセージ `#体重 60kg` とその体重の記録（60.0kg）。目標 60.0kg と同じなので、ホームの目標カードは「届きました」になる（画面側の判定。DB の goal_achieved_at は付いていない）
  - [ ] オーナー作業: Mobile のアプリの更新（TestFlight / ストア）。DB の作業は済んでいる
- [ ] **10.4 Mobile オフライン Outbox**（cat7 7-A: 送信キュー + client_generated_id 重複防止。10.2 の決定に従い範囲確定） — PR1（記録のシートの送信キュー）実装・QA 済み（2026-12-07、ブランチ `feature/offline-outbox`、PR 前）。残りは PR1 のマージとアプリの更新（オーナー）・PR2
  - [x] 設計: `docs/superpowers/specs/2026-12-06-offline-outbox-design.md`（2026-12-06、ブランチ `feature/offline-outbox`。10.2 のブランチの上）。D1〜D8 はすべて A（オーナーが 2026-12-06 に決定）。PR は2本（PR1 = キューと記録のシート、PR2 = チャットと「トレーナーにも送る」）
  - [ ] PR1: キューと記録のシート（計画 `docs/superpowers/plans/2026-12-06-offline-outbox-pr1.md`）— 実装・QA 済み（2026-12-07、PR 前。#144〈10.2〉の上に積んで作り、2026-12-13 に #144 のマージ後の develop へ載せ直した）
    - [x] 送信キュー（`lib/features/outbox/`）: 項目と端末の保存（アカウントごとの JSON・写真のコピー）・まとめ方と結果の分け方・決めたパスへの写真のアップロード（重複は成功）・provider・送る係（前面にある間だけ、古い順。ログアウトで止めてキューを消す）
    - [x] 記録のシート: 保存をキューに通す（5 秒で結果が出なければシートを閉じて「送信待ち」）。体重・運動・食事のシート。送信待ちの記録の編集・削除・「直して送る」
    - [x] 記録のタブ（体重・食事・運動）: 送信待ちの件数と「今すぐ送る」・送れなかった件数・行のラベル（送信待ち・変更を送信待ち・削除を送信待ち・送れませんでした）・送れなかったときのダイアログ。グラフ・集計は届いてから
    - [x] リマインダー: 送信待ち（待ち・送信中）の今日の作成を記録済みに数える
    - [x] 検証: 単体テスト 2425 → 3008 件 PASS・`flutter analyze` は既存の 28 件のみ
    - [x] QA（隔離スタック。API の入口〈kong〉を止めて圏外、一時停止して返事なし）
      - iOS シミュレータ（iPhone 18 Pro / iOS 27）:
        - 圏外で体重 → シートがすぐ閉じて「送信待ちにしました。つながったら送ります」・行の「送信待ち」・「送信待ち 1 件」と「今すぐ送る」→ アプリを終了し、つないでから起動すると 1 件だけ届く（日時は押した時刻で、届いた時刻ではない）
        - 返事が無いときに運動 → 5 秒でシートが閉じる → 戻すと、止まっていた要求も DB に届いていたが、送り直しは主キーの重複の読み直しになって 1 件だけ（日時は押した時刻）
        - 圏外で食事（写真あり）→ 送信待ちの行に端末の写真 →「今すぐ送る」で届く（写真の上げる先は `<uid>/<photoId>.jpg`、ストレージは 1 枚だけ、端末のコピーは消える）
        - 送信待ちの作成の編集（値が変わり、ラベルは「送信待ち」のまま）・削除（1 回送っているので「削除を送信待ち」。つないだあと DB に行は残らない）
        - 届いている行の圏外での編集（「変更を送信待ち」→ 届くと値だけ変わり、日時はそのまま）・削除（「削除を送信待ち」で押せない → 届くと DB からも消える）
        - 送れなかったとき: 行が無い（編集の対象を DB で先に消す）→「送れなかった記録が 1 件あります」・先頭に「体重の記録の変更」→ ダイアログは「消す」「閉じる」だけ／内容が拒まれる（一時の CHECK で 150 を拒ませる）→「直して送る」→ 65 にして保存で届く（日時は押した時刻）
        - 圏外で「今すぐ送る」→「まだ送れていません。つながったら送ります」
        - ログアウト: 確認の本文が「まだ送っていない記録が 1 件あります。ログアウトすると、これらは送られません。」→ キューのファイルが消える → 入り直しても知らせは出ず、DB にも届かない
        - リマインダー: 昼食と夕食を同じ時刻にし、圏外で夕食を記録 → その時刻には昼食の通知だけが届く → つなぐと夕食は 1 件だけ届く（日時は押した時刻）
        - 文字の大きさを最大（約 2 倍）・ダーク: 2 つの知らせ・行のラベル（「送信待ち」「変更を送信待ち」「送れませんでした」）・ダイアログ（操作は縦に並ぶ）・トーストが切れずに折り返す。ダイアログの「消す」で送れなかったものが消え、つなぐと残りの作成と変更が届く
      - Android エミュレータ（Android 17）:
        - 圏外で体重と食事（写真あり）→ 送信待ち → つなぐと約 25 秒で 2 件とも自動で届く（写真も。ストレージは 1 枚）
        - 戻るボタン: 送れなかったときのダイアログを閉じる（項目はそのまま）・何も変えていない「直して送る」のシートはそのまま閉じる・変えていればキーボードを閉じたあとに破棄の確認 →「キャンセル」で戻って保存すると、同じ記録の id のまま届く
        - 圏外で「今すぐ送る」→「まだ送れていません。つながったら送ります」
    - [ ] オーナー作業: この PR のマージ、Mobile のアプリの更新（TestFlight / ストア）。DB・サーバーの作業は無い
    - 別タスクの候補（QA で見つけたもの。今回は直さない）
      - 10.4 で入ったもの:
        - 圏外が長く続くと送り直しの間隔が 5 分の段になり、つながってもアプリを前面に置いたままだと最長 5 分送られない（QA では、つないでから届くまで約 5 分かかった。前面に戻す・「今すぐ送る」ならすぐ送る）。間隔の段（設計 §8 で、QA の使い心地を見て変えてよいとしたもの）を短くするかを決める
        - 期間の外の送信待ちの作成（例: 今週の表示で先週の日時を選んだ記録）は、件数の知らせには数えるが一覧には出ない（期間を広げると出る）
        - まだ一度も届いていない作成を消すと「削除を送信待ち」になる（判断 18）。行は一覧に出ないが、件数の知らせには数える。それまでの試行がすべて通信の失敗（サーバーに届いていないと分かる）なら消し合う、という改め方がある
        - 圏外で一覧を読み直すと（ログインしてすぐ・初めて開くタブ・送信待ちが届いて読み直されたあとのタブなど）「読み込めませんでした」になり、送信待ちの行は出ず件数の知らせだけになる
        - `FcInlineNotice.info`（送信待ちの件数）のライトの文字のコントラストが約 4.47:1 で、4.5:1 にわずかに届かない
      - 前からあるもの:
        - 体重のタブの「〜を記録」の上の余白が 16 で、食事・運動の 32 とそろっていない
        - 食事のタブの月のカードの見出しが、幅 320・文字 2.0 倍で 41px はみ出す（`record_month_card.dart`）
        - 体重のタブの期間のチップが、文字 2.0 倍で語の途中で折り返す（「3ヶ / 月」「全期 / 間」）
        - iOS で食事のシートの写真を選ぶと、選び終えたあとにキーボードが残ることがある（写真を選ぶ前に入力欄のフォーカスを外していない。10.2 から。内容の欄を押してからシートを閉じると消える）
        - 体重のタブの「現在の体重と目標」のカードは、つながったあと自動では読み直さない。体重のタブには引っ張って読み直す操作が無く、ほかの端末での変更は期間を切り替えるまで出ない。圏外で読み込めなかったカードも、届いたものが無ければ「再試行」を押すまでそのまま
        - 運動のカードに時間が出ない
        - 設定の通知の設定は、圏外だと「通知設定を読み込めませんでした」になる
  - [ ] PR2: チャットのメッセージと「トレーナーにも送る」（`parse-message-tags` のデプロイあり）
    - 調べたこと（2026-12-06）: チャット（8.9）と記録のシート（10.2）は端末で決める id と主キーの重複で二重を防げているので、カタログの `client_generated_id` の列は要らない。キュー・圏外の検知・バックグラウンドの処理は無く、失敗した入力はシートや入力欄を閉じると消える。タグから作る記録の日時はメッセージの `created_at`（サーバーが決める）なので、遅れて届くと届いた時刻になる。5.14 で、顧客が書ける記録の日時は今の31日前〜10分後。圏外で起動すると「読み込めませんでした」で止まる（8.7）

---

## バックログ（フェーズ11以降の候補）

> 優先順位は横断レビュー4節の11位以下 + 各カテゴリの拡張案。詳細はすべてカタログ参照。

- **AI・Pro 価値**: AI返信候補（cat1 3-A、Pro の目玉としてフェーズ6直後への繰り上げ候補）/ AI相談（cat1 4-A）/ 週次自動サマリー（cat1 5-A）/ AIワークアウトプラン下書き（cat8 8-8-A）— いずれも着手前に `ai_usage_logs` 統一（統合判断6）と原価試算が必要
- **コミュニケーション**: LINE通知連携（cat6 1-A）/ トレーナーモード（cat6 1-C・中期本命）/ 一斉送信（cat6 2-A）/ テンプレート = `templates(kind)` 統一（cat6 3-A + cat1 3-B/7-A）/ 動画添付（cat6 4-A、egress コスト試算必須）/ 種目参考URL→種目ライブラリ（cat6 5-A→5-B、統合判断4）
- **記録・データ**: 活動量連携 + カロリー収支ダッシュボード（cat5 A-1/A-2）/ バーコード・食品DB（cat5 B-1/B-2）/ AI推定の修正差分ログ（cat5 C-1）/ 過去日付記録 + スクショ1日一括（cat5 D-1/D-2）/ 期間統計（cat5 E-1/E-2）/ 体組成・周囲径・水分（cat5 F-1〜F-3）/ 体重予測の Mobile 表示（cat2 7-A）
- **スケジュール**: 予約リクエスト承認制（cat4 課題1-A）/ オフ日・トレーナーステータス（cat4 課題4）/ カレンダーD&D・一括入力（cat4 課題5）/ ICSフィード→Google Calendar 連携（cat4 課題6）
- **収益・グロース**: Stripe Connect 決済代行（cat3 2-B）/ 紹介コード（cat3 5-A、統合判断5）/ 進捗写真（cat2 5-A、統合判断3）→ シェアカード（cat8 8-1-A）/ チャレンジ・リーダーボード（cat8 8-2-A、母数が立ってから）/ Android QA 基盤（cat8 8-6-A）
- **顧客体験**: 目標詳細画面・相談導線（cat2 6-A/6-B）/ 顧客向け週次サマリー配信（cat1 5-B）/ オンボーディング拡張（フェーズ3 + cat2 3-B）
- **横断基盤（未着手分）**: エラー監視（Sentry等）/ 監査ログ / バックアップ・PITR / プロダクト分析基盤（PostHog等）/ `messages.metadata` レジストリ文書 / トレーナー変更時のデータ引継ぎ方針 / 運営→ユーザーのお知らせチャネル
