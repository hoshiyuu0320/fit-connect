# 記録タブからの直接記録（フェーズ10.2）Implementation Plan

> **For agentic workers:** コントローラー（マネージャー）がタスクごとにサブエージェントへ渡す。担当のタスクの「完了条件」をすべて満たしてから報告する。ほかのタスクの範囲には手を出さない（要るものが足りなければ報告に書く）。

**Goal:** 記録タブの体重・食事・運動から、メッセージを送らずに記録の表へ直接書けるようにする。「トレーナーにも送る」をオンにしたときだけ、今までどおりタグ付きのメッセージで送る。直接記録した分は記録タブで直せる・消せる。リマインダーの通知を押すと記録のシートが開く。Web は2か所だけ直す。

**Architecture:**
- 書き込みは各 repository（体重・食事・運動）の作成・更新・削除を直して使う。共通の部分（20秒の時間切れ、端末で決めた id の重複〈23505〉の読み直し、更新で送ってよい列、拒否の見分け）は `lib/shared/data/record_write.dart` に置く
- 画面の外の処理（保存・送信・保存のあとの読み直し・リマインダーの予約し直し）は keepAlive の provider `recordWriteServiceProvider` にまとめる。記録タブのページは作り直されるので、ページの `WidgetRef` に頼らない
- 入力は構造化した値（下書き）にし、タグの文字列は共通の関数で作る。チャットのフォームも同じ関数を使う
- 画面は1つのシートの枠（題名・閉じる・スクロール・下の主ボタン・失敗の知らせ・保存中の固定・破棄の確認）に、種類ごとのフォームを入れる
- DB の変更は無い（5.14 の書き込みのガードに乗る。PR #143、2026-12-06 に本番へ適用）

**Tech Stack:** Flutter 3.41.9（fvm）・Riverpod（コード生成）・supabase_flutter／Next.js 15・vitest（Web の2か所）

**Spec:** `docs/superpowers/specs/2026-11-29-quick-record-design.md`（D1〜D8 はすべて A。§11 の前提もそのまま）

## Global Constraints

- 返答・コメント・UI の文言・報告は日本語。UI の文言は下の「文言」の表の文字列をそのまま使う
- Mobile は `fit-connect-mobile/` で `fvm flutter ...`。コード生成は `fvm dart run build_runner build --delete-conflicting-outputs`。テストは `fvm flutter test <ファイル>`、最後に `fvm flutter test` の全体と `fvm flutter analyze`
- `pubspec.lock` の変更（`pub get` が `meta`・`test_api` を SDK に合わせて下げる）は戻さなくてよいが、コミットしない
- `.env*`・`dev_login.json` を開かない・表示しない・コピーしない（`assets/.env` はテスト用のダミーが置いてある）
- 本番の Supabase に読み書きしない。migration は作らない
- 依存パッケージを足さない
- UI は FIT-CONNECT Design System（`AppColors.of(context)`・`AppTextStyles`・`AppSpacing`・`AppRadius`・`AppSizes`・`shared/widgets/fc/`）。静的な色の定数・数値の直書き・絵文字を使わない。アイコンは Lucide
- 新しく作った・見た目を変えた Widget には、`fit-connect-mobile/CLAUDE.md` の形のプレビュー関数
- 作業は worktree `/Users/hoshidayuya/Documents/FIT-CONNECT/feature-quick-record`（ブランチ `feature/quick-record`）だけで行う。ほかの worktree を触らない。素の `git stash` を使わない
- 実装者はコミット・push をしない（コントローラーがタスクごとに確かめてコミットする）。サブエージェントを起動しない
- 同時に別のタスクが同じ worktree で動いていることがある。自分のタスクのファイル以外を書き換えない・戻さない。`build_runner` の生成物の差分が自分の変更と無関係なら、それには触れない

## Review Focus

1. 送り直しで二重にならない（端末で決めた id・23505 の読み直し。記録とメッセージの両方）
2. 「今」のときは `recorded_at` を送らない。選んだときは UTC（末尾 `Z`）
3. 5.14 の拒否（42501 + 固定のコード）を、通信の失敗・時間切れと分けて知らせる。どちらも入力は残す
4. 保存中・入力のあるシートが、ドラッグ・背景のタップ・戻る・閉じるボタン・通知のタップで黙って閉じない
5. 食事の写真: 1枚でも上がらなければ記録しない／上がった写真は送り直しで使い回す／破棄したら消す／記録を消したら消す／推定用の写真の掃除は今のチャットと同じ
6. 保存のあと、記録タブ・ホームの今日のまとめ・記録の連続・リマインダーがそろって変わる
7. チャットのフォームが送る文字列・推定の metadata が変わらない（体重の小数2桁が不可になる以外）
8. 文字の大きさ 2.0・幅 320・ダーク・タップ領域 44 以上・読み上げのラベル

## 計画上の判断（設計書に明記の無い点）

1. **編集の日時**: 元の日時が「7日前の 0:00〜今」の中なら、その範囲で変えられる。外なら行を押せなくし「7日より前の記録は日時を変えられません」と添える（5.14 は日時を変えたときだけ範囲を見るので、値だけ直すのは通る）
2. **日時を選ぶ部品**: アプリに Material の日本語の設定が無く、Material の日付の選択は英語で出る。リマインダーの時刻のシートと同じ `CupertinoDatePicker`（`dateAndTime`、24時間）にし、日付の列を日本語にする上書きを共通の部品にする
3. **食事の編集**: 区分・内容・写真（外す・足す）・日時を直せる。AI の推定の値は読むだけで出し、編集では推定しない。外した写真は保存できたあとにストレージから消す
4. **食事の AI 推定の入力**: 写真があれば `photo`、無ければ `text`。チャットのスクリーンショットの取り込みのモードは、記録のシートには入れない
5. **運動の写真・距離**: 出さない（設計書 §10）
6. **「トレーナーにも送る」**: 担当トレーナーが分からない（`currentTrainerIdProvider` が null）ときは出さない
7. **破棄の確認を出す「入力あり」**: 作成では、文字の欄のどれかが空でない・写真がある・推定した・日時を選んだ、のどれか。編集では、元の値から1つでも変えたとき。区分・種類・スイッチだけを変えたときは出さない
8. **体重のタグの数値**: 整数なら `65`、小数なら1桁（`65.2`）。チャットの体重の検証も「小数1桁まで」にそろえる
9. **使われなくなるコード**: 3つの provider の `addRecord`・`updateRecord`・`deleteRecord`、食事・運動の今の更新のメソッド、体重・食事・運動の画面の `onOpenMessages`、D7 で使われなくなる通知の行き先（ほかで使われていなければ）は消す。サマリのタブの「メッセージから記録する」はそのまま
10. **ホームの「メッセージから記録できます」**（今日のまとめの食事の行）は設計の範囲外なので変えない（報告で触れる）

## UI の指針（ui-ux-pro-max の結果を DS に合わせたもの）

- 入力欄には見える見出しを付ける（プレースホルダーだけにしない）
- 検証は、欄を離れたときと主ボタンを押したときに行い、文言は欄のすぐ下に出す。シート全体の失敗は主ボタンのすぐ上に `FcInlineNotice.error`
- 保存中は入力と操作を固め、主ボタンに進み具合（`FcButton` の `loading` と `loadingLabel`）。シートは閉じられない
- 成功は短いトースト（SnackBar。テーマの floating）。シートの中では SnackBar を使わない（下に隠れる）
- 削除・破棄は確認してから。破壊的な操作は error の色の文字＋アイコン（色だけで伝えない）
- タップ領域は 44 以上、主ボタンは高さ 48。アイコンだけの操作には `semanticLabel`。題名は Semantics の header
- 文字を 2.0 倍にしても縮めず、積み直す（固定の高さ・行数にしない）。幅 360 未満は左右 16
- 色・余白・角丸はトークンだけ（ライト・ダーク両方で確かめる）。ボトムシートの色と角丸は `bottomSheetTheme`
- フォームは `TextEditingController` を持つ StatefulWidget（下書きは State に持つ）

## 文言（一字一句このまま）

| 場所 | 文言 |
|---|---|
| 入口のボタン | 「体重を記録」「食事を記録」「運動を記録」 |
| 空の状態の操作 | 「記録する」 |
| 空の状態の説明（題「まだ記録がありません」は今のまま） | 体重「体重を記録すると、ここに推移が表示されます。」／食事「食事を記録すると、ここに記録が並びます。」／運動「運動を記録すると、ここに記録が並びます。」（メッセージのタグの書き方の案内は消す） |
| シートの題名（作成） | 「体重を記録」「食事を記録」「運動を記録」 |
| シートの題名（編集） | 「体重の記録を編集」「食事の記録を編集」「運動の記録を編集」 |
| 閉じるボタンの読み上げ | 「閉じる」 |
| 主ボタン | 作成「記録する」（進行中「記録しています…」）／送る「送る」（進行中「送っています…」）／編集「保存」（進行中「保存しています…」） |
| 体重の欄 | 見出し「体重」・単位「kg」／「ひとこと」 |
| 食事の欄 | 区分「朝食」「昼食」「夕食」「間食」／「内容」／「写真」 |
| 運動の欄 | 種類「筋トレ」「有酸素」／「内容」／「時間」・単位「分」／「消費カロリー」・単位「kcal」 |
| 日時の行 | 見出し「日時」／値「今」または「12月5日（金）19:30」／送るとき「送った時刻になります」／編集で範囲外「7日より前の記録は日時を変えられません」 |
| 日時を選ぶシート | 題名「日時を選ぶ」／「キャンセル」「決定」「今にする」／今日の日付の列「今日」 |
| 「トレーナーにも送る」 | 見出し「トレーナーにも送る」／オフ「トレーナーの記録の画面には出ます。通知はしません」／オン「メッセージとして送ります。トレーナーに通知が届きます」／押せないとき「過去の日時の記録は送れません」 |
| 検証 | 体重「20〜300 kg の数字を、小数1桁までで入れてください」／食事「内容か写真のどちらかを入れてください」／運動の時間・消費カロリー「1以上の整数で入れてください」 |
| 失敗（作成） | 「記録できませんでした。入力はそのまま残しています。通信の状態を確認して、もう一度お試しください。」 |
| 失敗（送る） | `ChatInput.sendFailedMessage`（8.9 と同じ） |
| 失敗（写真） | 「写真を保存できませんでした。入力と写真はそのまま残しています。通信の状態を確認して、もう一度お試しください。」（送るときは `ChatInput.photoFailedMessage`） |
| 失敗（編集） | 「保存できませんでした。入力はそのまま残しています。通信の状態を確認して、もう一度お試しください。」 |
| 失敗（削除） | 「削除できませんでした。通信の状態を確認して、もう一度お試しください。」 |
| 拒否（日時の範囲の外） | 「日時を確かめてください。端末の時計がずれていると記録できません。」 |
| 拒否（ほか） | 作成「記録できませんでした。」／編集「保存できませんでした。」／削除「削除できませんでした。」 |
| 成功 | 「記録しました」「送りました」「保存しました」「削除しました」 |
| 削除 | 操作「この記録を削除」／確認の題「この記録を削除しますか？」・「キャンセル」「削除する」 |
| 破棄の確認 | 題「入力を破棄しますか？」・「キャンセル」「破棄する」 |
| 食事の AI | 「AI で推定」／推定中「推定しています…」／確認の主ボタン「この内容で記録する」（送るとき「この内容で送る」） |
| 一覧のラベル | 「メッセージから」「ヘルスケアから」 |

## ファイル構成

| ファイル | 役割 | Task |
|---|---|---|
| `lib/shared/data/record_write.dart`（新規） | 時間切れ・作成（23505 の読み直し）・更新（直せる列）・削除・拒否の見分け | 1 |
| `lib/features/{weight,meal,exercise}_records/data/*_repository.dart`（変更） | 端末の id・「今」は日時を送らない・推定の列・更新・削除 | 1 |
| `lib/features/meal_records/models/meal_record_model.dart`（変更） | `aiSource` | 1 |
| `lib/features/{weight,meal,exercise}_records/providers/*_records_provider.dart`（変更） | 使われていない add/update/delete を消す | 1 |
| `lib/features/quick_record/models/record_drafts.dart`（新規） | 種類・下書き・入力の読み取り・タグの文字列 | 2 |
| `lib/features/messages/presentation/widgets/structured_tag_form.dart`（変更） | タグの文字列を共通の関数で | 2 |
| `lib/features/messages/providers/message_sent_effects.dart`（新規）・`messages_provider.dart`（変更） | 送れたあとの処理を共通に | 2 |
| `lib/features/meal_records/utils/meal_estimation_payload.dart`（新規）・`chat_input.dart`（変更） | 推定の metadata と記録の列 | 2 |
| `lib/features/messages/presentation/widgets/meal_estimation_confirm_view.dart`（変更） | 主ボタンの文言などを引数に | 2 |
| `lib/features/quick_record/providers/record_write_service.dart`（新規） | 保存・送信・保存のあとの処理 | 3 |
| `lib/features/quick_record/data/record_photo_storage.dart`・`meal_estimator.dart`（新規） | 写真の保存・推定を差し替えられる形に | 3 |
| `lib/features/quick_record/presentation/widgets/*`（新規） | シートの枠・日時・スイッチ・入口のボタン | 4a |
| `lib/shared/widgets/japanese_cupertino_localizations.dart`（新規）・`reminder_time_picker_sheet.dart`（変更） | ホイールの日本語 | 4a |
| `lib/features/quick_record/presentation/weight_record_sheet.dart`（新規）・体重の画面（変更） | 体重 | 4b |
| `lib/features/quick_record/presentation/meal_record_sheet.dart`（新規）・食事の画面・`meal_card.dart`（変更） | 食事 | 5 |
| `lib/features/quick_record/presentation/exercise_record_sheet.dart`（新規）・運動の画面・カード（変更） | 運動 | 6 |
| `notification_navigation_provider.dart`・`main_screen.dart` ほか（変更） | 通知からシート（D7） | 7 |
| `fit-connect/src/...`（変更） | Web の2か所 | 8 |

**順序**: Task 1・2・8 は同時に進める（触るファイルが重ならない）。Task 3 は 1・2 のあと。Task 4a → 4b → 5・6 → 7。Task 9・10 はコントローラー。

---

### Task 1: 記録の書き込みの層（Mobile）

**目的:** 設計書 §5 の書き込みの決まりを repository に入れる。画面からはまだ呼ばない。

**参照:** `lib/features/messages/data/message_repository.dart`（`sendMessage` の 23505 の扱い・`_isDuplicateId`・時間切れ）、`test/features/messages/data/message_repository_test.dart`（偽のサーバーと注入の手本）、`test/shared/fake_supabase_rest_server.dart`、`supabase/functions/parse-message-tags/index.ts`（食事の推定の列）

1. `lib/shared/data/record_write.dart`
   - `const Duration recordWriteTimeout = Duration(seconds: 20);`
   - `Future<Map<String, dynamic>> insertOwnRecord({required SupabaseClient client, required String table, required Map<String, dynamic> row, String columns = '*', required Duration timeout})`
     - `row` は `id` と `client_id` を必ず含む（無ければ `ArgumentError`）
     - `insert(row).select(columns).single().timeout(timeout)`
     - 主キー（`<table>_pkey`）の重複（23505）なら、同じ `columns` で `eq('id', id).eq('client_id', clientId).maybeSingle().timeout(timeout)` を読み直し、行があれば返す。無ければ元の例外を投げ直す。重複の見分け方は `MessageRepository._isDuplicateId` と同じ考え方にする
     - ほかの例外・時間切れ（`TimeoutException`）はそのまま投げる
   - `const Map<String, Set<String>> recordEditableColumns` — 5.14 で直せる列（設計書 §6）。`weight_records`: weight・notes・recorded_at／`meal_records`: meal_type・notes・images・calories・protein_g・fat_g・carbs_g・estimated_by_ai・ai_foods・ai_source・recorded_at／`exercise_records`: exercise_type・memo・images・duration・distance・calories・recorded_at
   - `Future<Map<String, dynamic>> updateOwnRecordColumns({required SupabaseClient client, required String table, required String id, required Map<String, Object?> changes, String columns = '*', required Duration timeout})` — `changes` が空、または直せない列を含むなら `ArgumentError`。値が `DateTime` なら `toUtc().toIso8601String()`。null はそのまま送る（列を空にする）。`update(changes).eq('id', id).select(columns).single().timeout(timeout)`
   - `Future<void> deleteOwnRecord({required SupabaseClient client, required String table, required String id, required Duration timeout})` — `delete().eq('id', id).timeout(timeout)`。消えた行が0でも成功（前の試行で消えていた）
   - 拒否の見分け: `class RecordWriteRejection { const RecordWriteRejection(this.code); final String? code; bool get isRecordedAtOutOfRange => code == 'RECORDS_RECORDED_AT_OUT_OF_RANGE'; }` と `RecordWriteRejection? recordWriteRejectionOf(Object error)`。`PostgrestException` の `code == '42501'` なら拒否。`message` が固定のコード（英大文字と `_` だけ。例 `RECORDS_COLUMN_LOCKED`）ならそれを `code` に、RLS の文などなら `code` は null。42501 でなければ null（通信の失敗・時間切れ・その他。送り直せる）
2. repository（体重・食事・運動）
   - コンストラクタ `XRepository({SupabaseClient? client, Duration writeTimeout = recordWriteTimeout})`。`client` が無ければ今と同じ `SupabaseService.client`。読み取りの振る舞いは変えない
   - 作成（直接記録）: `id` を必須にし、`source: 'manual'` を入れる。`recordedAt` が null なら `recorded_at` を送らない（サーバーの `now()`）。あれば `toUtc().toIso8601String()`。`message_id`・`created_at`・`updated_at` は送らない。`insertOwnRecord` を使う
     - 体重 `createWeightRecord({required String id, required String clientId, required double weight, String? notes, DateTime? recordedAt})`
     - 食事 `createMealRecord({required String id, required String clientId, required String mealType, String? notes, List<String>? images, Map<String, dynamic>? estimateColumns, DateTime? recordedAt})` — `estimateColumns` は推定の列（calories・protein_g・fat_g・carbs_g・ai_foods・estimated_by_ai・ai_source）をそのまま足す。ほかのキーがあれば `ArgumentError`
     - 運動 `createExerciseRecord({required String id, required String clientId, required String exerciseType, String? memo, int? duration, double? calories, DateTime? recordedAt})`。作成・更新の `select` は読み取りと同じ `'*, messages(tags, content)'` にして `ExerciseRecord.fromJson` で返す
   - 更新（直接記録の編集）: `updateWeightRecordColumns(String id, Map<String, Object?> changes)`・`updateMealRecordColumns`・`updateExerciseRecordColumns`。`updateOwnRecordColumns` を使い、更新後の行をモデルで返す
     - 体重の今の `updateWeightRecord` と `createWeightRecordWithSource`（ヘルスケアの取り込みが使う）は変えない
     - 食事・運動の今の `updateMealRecord`・`updateExerciseRecord`（使われていない）は消す
   - 削除: `deleteWeightRecord(String id)` などを `deleteOwnRecord` に（20秒）
3. モデル: `MealRecord` に `aiSource`（`ai_source`、`String?`。`copyWith` にも）。`WeightRecord` の `source` のコメントに `manual` を足す。コード生成
4. provider: `WeightRecords`・`MealRecords`・`ExerciseRecords` の `addRecord`・`updateRecord`・`deleteRecord`（どこからも呼ばれていない）を消す
5. テストの偽物: `test/features/meal_records/presentation/meal_test_support.dart` の `FakeMealRepository`、`test/features/exercise_records/presentation/exercise_test_support.dart` の `FakeExerciseRepository` を新しいメソッドの形に合わせる（書き込みは今と同じく `UnimplementedError` でよい）

**テスト**（`FakeSupabaseRestServer` の `server.client()` を注入。時間切れは短くして `hang` で作る）
- `test/shared/data/record_write_test.dart`（新規）: 23505（`<table>_pkey`）で読み直して返す／読み直しで行が無ければ元の例外／別の制約の 23505 は読み直さない／42501 は読み直さない／作成の時間切れ・読み直しの時間切れが `TimeoutException`／`updateOwnRecordColumns` の `ArgumentError`（空・直せない列）・DateTime が `Z` で終わる文字列・null を送る／`recordWriteRejectionOf`（42501＋固定のコード、42501＋RLS の文、23505、`TimeoutException`、`SocketException`）
- 各 repository のテスト: 作成の本文（id・client_id・source=manual があり、`recorded_at` が無い／渡したときは `Z` で終わる。message_id・created_at・updated_at が無い）、食事の推定の列、運動の `select`、更新の本文（渡した列だけ・null）、削除のクエリ（`id=eq.<id>`）
- 今の「日時が無いと今を書く」テスト（`meal_repository_test.dart` の作成・`exercise_repository_test.dart` の作成）は、`recorded_at` を送らないことを確かめる形に直す

**完了条件**
- [ ] 上のテストが通る。`fvm flutter analyze` に新しい警告が無い。`fvm flutter test` の全体が通る
- [ ] `health_sync_provider.dart` の書き込みの振る舞いが変わらない

### Task 2: 下書き・タグの文字列・送れたあとの処理・推定の中身（Mobile）

**参照:** `structured_tag_form.dart`（各フォームの `_composedText`・`_isValid`・`_getDefaultMealType`）、`meal_records/presentation/widgets/meal_type.dart`・`exercise_records/presentation/widgets/exercise_kind.dart`（表示名の対応）、`chat_input.dart` の `_handleSendWithEstimation`・`_humanError` の場所、`messages_provider.dart` の `sendMessage` の末尾、`supabase/functions/parse-message-tags/index.ts` の `createMealRecord`

1. `lib/features/quick_record/models/record_drafts.dart`
   - `enum RecordKind { weight, meal, exercise }`
   - 下書き: `WeightDraft({required double weightKg, String? note})`・`MealDraft({required String mealType /* breakfast・lunch・dinner・snack */, String? content})`・`ExerciseDraft({required String exerciseType /* strength_training・cardio */, String? content, int? minutes, int? kcal})`。文字は前後の空白を除き、空なら null。`==` と `hashCode` を持つ（送り直しの id の使い回しの比較に使う）
   - 入力の読み取り: `double? parseWeightKg(String text)` — 20〜300、小数は1桁まで（`65.25`・`65.`・空・全角は null）。`int? parsePositiveInt(String text)` — 1以上の整数
   - 区分の既定 `String defaultMealTypeAt(DateTime localTime)` — チャットと同じ（5〜9時 breakfast、10〜14時 lunch、15〜19時 dinner、ほか snack）
   - タグの文字列（チャットのフォームの「挿入」と同じ形）
     - `weightTagText` → `#体重 65.2kg`、ひとことがあれば `#体重 65.2kg 朝イチ`。数値は整数なら `65`、小数なら1桁
     - `mealTagText` → `#食事:朝食`、内容があれば `#食事:朝食 鮭とごはん`
     - `exerciseTagText` → `#運動:筋トレ`、`#運動:筋トレ スクワット 30分 200kcal`（内容・分・kcal は値があるものだけ、この順）。種類の表示名は「筋トレ」「有酸素」
   - 区分・種類の表示名は、既存の `meal_type.dart`・`exercise_kind.dart` の対応を使う（同じ対応を二重に持たない。足りなければそこに足す）
2. チャットのフォーム: 体重・食事・運動の「挿入」で返す文字列を、下書きを作って上の関数で作る形にする。体重の検証も `parseWeightKg`、区分の既定も `defaultMealTypeAt`。プレビューの `--` の表示と見た目は変えない。既存のテストで文字列が変わるもの（例: `65.0` → `65`）は直して、報告に書く
3. 送れたあとの処理: `PaginatedMessages.sendMessage` の末尾の2つ（`recordReminderSyncProvider.onMessageSent`・`recordStreakTagOverlayProvider.notifier.onMessageSent`）を `void runMessageSentEffects(Ref ref, {required List<String> tags, required DateTime createdAt})`（`message_sent_effects.dart`）に移し、`PaginatedMessages` から呼ぶ。1通につき1回の見張り（`_handledSentIds`）は `PaginatedMessages` に残す
4. `lib/features/meal_records/utils/meal_estimation_payload.dart`
   - `String mealEstimationSource({String? appName, required bool hasImages})` → `screenshot:<app>`／`photo`／`text`（今の `chat_input.dart` と同じ決め方）
   - `Map<String, dynamic> mealEstimationMetadata(MealEstimationResult e, {required String source})` → `{'meal_estimation': {foods, calories, protein_g, fat_g, carbs_g, source}}`（今と同じ形）。`chat_input.dart` はこれを使う
   - `Map<String, dynamic>? mealEstimationColumns(MealEstimationResult e, {required String source})` → `calories`・`protein_g`・`fat_g`・`carbs_g`・`ai_foods`・`estimated_by_ai: true`・`ai_source`。`parse-message-tags` の `createMealRecord` が推定を入れる条件・`ai_foods` の形とそろえ、条件に合わなければ null
   - 推定の失敗の文言（`MealTagForm` の `_humanError`）を `String mealEstimationErrorText(Object error)` として同じファイルに出し、`MealTagForm` はそれを使う
5. `MealEstimationConfirmView`: 主ボタンの文言（既定「この内容で送信」）・進行中の文言（既定「送信しています…」）・「送信される内容」の見出しを出すか、を引数で変えられるようにする（既定のままならチャットの見た目は変わらない）

**テスト**
- `test/features/quick_record/models/record_drafts_test.dart`（新規）: `parseWeightKg`（20・300・19.9・300.1・65.25・`65.`・全角・空）、`parsePositiveInt`、区分の既定の境目（4:59・5:00・9:59・10:00・14:59・15:00・19:59・20:00）、3つのタグ（値の有無の組み合わせ）、`==`
- `test/features/meal_records/utils/meal_estimation_payload_test.dart`（新規）: source の3通り、metadata の形、列（条件に合わないと null）、失敗の文言
- 既存の `structured_tag_form_test.dart`・`messages_provider_test.dart`（送れたあとの処理・送り直しで1回）・`chat_input_estimation_send_test.dart` が通る

**完了条件**
- [ ] テストが通る。チャットの見た目・送る文字列・metadata が変わらない（体重の小数2桁が不可になる以外）。`fvm flutter analyze`・`fvm flutter test` の全体が通る

### Task 3: 保存の service（Mobile）

**参照:** Task 1・2 の成果、`health_sync_provider.dart` の保存のあとの invalidate、`sleep_records_provider.dart` の `upsertWakeupRating`、`test/features/sleep_records/sleep_records_provider_test.dart`・`test/features/messages/providers/messages_provider_test.dart`（ProviderContainer の手本）、`test/features/record_reminders/fake_record_reminder_sync.dart`

1. `lib/features/quick_record/providers/record_write_service.dart` — `@Riverpod(keepAlive: true) RecordWriteService recordWriteService(Ref ref)`。テストで `implements` して差し替えられる普通のクラスにする
   - 作成（顧客の id は `currentClientIdProvider`。無ければ `StateError`）
     - `Future<void> createWeight({required String id, required WeightDraft draft, DateTime? recordedAt})`
     - `Future<void> createMeal({required String id, required MealDraft draft, List<String> imagePaths = const [], Map<String, dynamic>? estimateColumns, DateTime? recordedAt})`
     - `Future<void> createExercise({required String id, required ExerciseDraft draft, DateTime? recordedAt})`
   - 更新（元の行と下書きを比べ、変えた列だけを送る。空にした項目は null。変えた列が無ければ何も送らずに成功）
     - `updateWeight({required WeightRecord original, required WeightDraft draft, DateTime? recordedAt})` — `recordedAt` が null なら日時は変えない
     - `updateMeal({required MealRecord original, required MealDraft draft, required List<String> imagePaths, DateTime? recordedAt})` — 成功したら、元にあって今は無い写真をストレージから消す（失敗は無視）
     - `updateExercise({required ExerciseRecord original, required ExerciseDraft draft, DateTime? recordedAt})`
   - 削除 `deleteRecord({required RecordKind kind, required String id, List<String> imagePaths = const []})` — 消せたら写真を消す（失敗は無視）
   - トレーナーにも送る `sendToTrainer({required String messageId, required RecordKind kind, required String text, required List<String> tags, List<String>? imagePaths, Map<String, dynamic>? metadata})` — `messageRepositoryProvider` の `sendMessage`（送り手は auth の user、受け手は `currentTrainerIdProvider`。無ければ `StateError`）。送れたら `runMessageSentEffects`。記録はサーバーが作るので、`refreshDelay`（既定3秒）のあとに保存のあとの読み直し（リマインダーは `onMessageSent` が扱うので読み直しだけ）
   - タグは本文から推し量らず（`parseMessageTags` は本文のどこかの「朝食」などで区分を決めるので、`#食事:夕食 朝食の残り` が朝食になる）、下書きから作る: `record_drafts.dart` に `List<String> weightMessageTags(WeightDraft)` → `['#体重']`、`mealMessageTags(MealDraft)` → `['#食事:朝食']` など、`exerciseMessageTags(ExerciseDraft)` → `['#運動:筋トレ']` などを足す（サーバーはタグの1つ目の「:」のあとで区分・種類を決める）
   - 例外は変えずに投げる（画面が `recordWriteRejectionOf` で見分ける）
   - 保存のあとの処理（作成・更新・削除のあと）
     - 体重: `weightRecordsProvider`・`latestWeightRecordProvider`・`weightStatsProvider` を invalidate（family はまるごと）
     - 食事: `mealRecordsProvider`・`mealRecordCountsProvider`・`todayMealCountProvider`
     - 運動: `exerciseRecordsProvider`・`weeklyExerciseCountProvider`
     - 共通: `recordStreakProvider` を invalidate、`unawaited(ref.read(recordReminderSyncProvider).refresh(reason: 'record_saved'))`
2. `lib/features/quick_record/data/record_photo_storage.dart` — `abstract class RecordPhotoStorage { Future<String?> upload(File file); Future<String?> uploadForEstimate(File file); Future<void> delete(String path); }`、`StorageService` を使う実装（user id は auth から。`uploadImage`・`uploadAiImage`・`deleteByPath`）と、その provider（keepAlive）
3. `lib/features/quick_record/data/meal_estimator.dart` — `MealEstimationApi.estimate` を包む provider（テストで差し替える）
4. テスト用の偽物 `test/features/quick_record/fakes.dart`（新規）: `FakeRecordWriteService implements RecordWriteService`（呼ばれた内容を記録し、次の呼び出しで投げる例外を指定できる）、`FakeRecordPhotoStorage`、偽の推定。Task 4 以降の画面のテストで使う

**テスト** `test/features/quick_record/providers/record_write_service_test.dart`（ProviderContainer。repository は偽のサーバーの client を注入した実物で上書き）
- 作成: POST の本文、そのあと一覧の provider が読み直される（GET の回数）、記録の連続が読み直される、リマインダーの `refresh` が `record_saved` で1回
- 更新: 変えた列だけ・null・何も変えなければ要求なし・外した写真は成功のあとだけ消す
- 削除: 要求と、成功のあとだけ写真を消す
- 送る: メッセージの POST（id・content・tags・image_urls・metadata）、送れたあとの処理が1回（`FakeRecordReminderSync.sentTags`・記録の連続の先取り）、遅れた読み直し（`refreshDelay: Duration.zero`）
- 失敗: 例外がそのまま届き、保存のあとの処理が動かない

**完了条件**
- [ ] テストが通る。`fvm flutter analyze`・`fvm flutter test` の全体が通る

### Task 4a: シートの枠・日時・「トレーナーにも送る」・入口のボタン（Mobile）

**参照:** `wakeup_record_sheet.dart`（シートの形）、`workout_completion_overlay.dart`（保存中の固定・キーボード・`FcInlineNotice`）、`reminder_time_picker_sheet.dart`（ホイールと日本語の上書き）、`settings_screen.dart` の `_showLogoutDialog`（破壊的な操作の色）、`app_theme.dart`（dialog・bottomSheet・SnackBar のテーマ）、`test/features/workout/presentation/widgets/workout_completion_sheet_test.dart`

1. `showRecordSheet<T>(BuildContext context, {required WidgetBuilder builder})` — `showModalBottomSheet(isScrollControlled: true, useSafeArea: true)`。記録のシートが開いている間にもう一度呼ばれたら、開かずに null を返す
2. `RecordSheetFrame`
   - 上: 題名（`AppTextStyles.sectionHeading`、Semantics の header）と `FcCloseButton`（読み上げ「閉じる」）
   - 中: スクロールできる中身
   - 下（中身のスクロールの外）: `errorMessage` があれば `FcInlineNotice.error`、主ボタン（`FcButton.block`。`saving` の間は `loading`）、任意の `footer`（編集の「この記録を削除」）
   - キーボードが出ても主ボタンと入力欄が隠れない
   - `saving` の間は、閉じるボタン・背景のタップ・ドラッグ・戻るで閉じない
   - `dirty` で閉じようとしたら「入力を破棄しますか？」（「キャンセル」／「破棄する」は error の色）。破棄なら `onDiscard` を呼んで閉じる。`dirty` でなければすぐ閉じる
   - `PopScope` を使う。Flutter 3.41.9 でドラッグで閉じるときに効くかをテストで確かめ、効かなければ `enableDrag: false`（取っ手も出さない）にして報告に書く
3. 成功の知らせ `showRecordToast(ScaffoldMessengerState messenger, String text)`。シートを開くページの messenger を、開く前に取っておいて使う
4. 失敗の文言を選ぶ関数 `recordWriteFailureText(Object error, {required RecordWriteAction action})`（`action` は create・send・update・delete）— 文言の表のとおり。`recordWriteRejectionOf` が日時の範囲の外なら日時の文言、ほかの拒否なら短い文言、拒否でなければ通信の文言。更新で行が見つからない（`PostgrestException` の `code == 'PGRST116'`。別の端末で消したなど。送り直しても通らない）も「ほかの拒否」と同じ短い文言にする
5. `RecordDateTimeField`
   - `value`（null は「今」）・`onChanged`・`enabled`・編集のときの `original`
   - 行: 見出し「日時」、値「今」／「12月5日（金）19:30」、押せるときは右に矢印。読み上げは「日時、今」など
   - 押すと「日時を選ぶ」のシート: `CupertinoDatePicker`（`dateAndTime`、24時間、1分刻み）。範囲は7日前の 0:00〜今（未来は選べない）。最初の位置は今の値（「今」なら今）で、範囲の外なら範囲に収める。「キャンセル」「決定」「今にする」（null に戻す）
   - 日付の列は「今日」／「12月5日(金)」、時・分の読み上げも日本語（`lib/shared/widgets/japanese_cupertino_localizations.dart` に、リマインダーの時刻のシートの上書きを移して広げる。リマインダーの見た目・読み上げは変えない）
   - `enabled: false`（送るとき）は値「今」と「送った時刻になります」
   - 編集で `original` が範囲の外なら押せない行にして「7日より前の記録は日時を変えられません」
   - 文字 2.0 倍でホイールが切れないこと（リマインダーのシートのやり方に合わせる）
6. `TrainerShareToggle`（`FcListRow.toggle` の形）— 見出し・説明は文言の表のとおり。`enabled: false` なら押せず、説明は「過去の日時の記録は送れません」
7. `RecordEntryButton` — `FcButton.pill(quiet: true, expand: true)`、Lucide の `plus`
8. それぞれのプレビュー関数

**テスト**
- 枠: 保存中は閉じるボタン・背景・ドラッグ・戻るで閉じない／入力ありで閉じると確認が出て、キャンセルで残り、破棄で `onDiscard` が呼ばれて閉じる／入力なしならすぐ閉じる／失敗の知らせが主ボタンの上／二重に開かない／タップ領域 44／文字 2.0・幅 320 であふれない
- 失敗の文言の関数（拒否の日時・ほかの拒否・通信・時間切れ × 4つの操作）
- 日時: 表示、範囲（7日前の 0:00 より前・今より後は選べない）、「今にする」、編集で範囲の外は押せない、送るときの表示
- スイッチ: 説明の切り替え、押せないとき

**完了条件**
- [ ] テストが通る。リマインダーの時刻のシートの既存のテストが通る。`fvm flutter analyze`・`fvm flutter test` の全体が通る

### Task 4b: 体重のシートと体重のタブ（Mobile）

1. `showWeightRecordSheet(BuildContext context, {WeightRecord? editing})`（`lib/features/quick_record/presentation/weight_record_sheet.dart`）
   - 欄: 体重（`FcTextField.number`、単位 kg）、ひとこと（任意）、日時、「トレーナーにも送る」（作成のときだけ。担当トレーナーがいないときは出さない）
   - 検証: `parseWeightKg`。欄を離れたときと主ボタンのとき、欄のすぐ下に出す
   - 日時とスイッチ: スイッチがオンなら日時は「今」で押せない。日時を選んでいるならスイッチは押せない
   - 作成: id は UUID v4。下書き・日時・送るかどうかが変わらない間は同じ id を使う（8.9 の `_messageIdFor` と同じ考え方。記録とメッセージで別の id）
   - 送る: `sendToTrainer(text: weightTagText(draft))`
   - 編集: 題名「体重の記録を編集」、主ボタン「保存」、`footer` に「この記録を削除」（Lucide `trash2`、error の色）→ 確認 → `deleteRecord`
   - 成功でシートを閉じ、トースト（文言の表）。失敗は `recordWriteFailureText`
2. 体重のタブ（`weight_record_screen.dart`）
   - 期間の切り替えの上に「体重を記録」
   - 記録が無いときの操作を「記録する」（シートを開く）に
   - 最近の記録: `source == 'manual'` の行だけ押せる（矢印。押すと編集のシート）。`message` の行に「メッセージから」、`healthkit` の行に「ヘルスケアから」と小さく出す。「手入力」の表示は無くす。読み上げに押せることが分かるラベル
   - クラスの説明のコメント（追加・編集・削除が無い）を直す。`onOpenMessages` を外し、`records_screen.dart`・`main_screen.dart` の受け渡しも体重の分を外す（サマリの分は残す）
3. 既存のテスト（`weight_record_screen_test.dart`・`records_screen_test.dart` の体重の「メッセージから記録する」）を新しい振る舞いに直す

**テスト**（`FakeRecordWriteService` で差し替え）: 入口からシートが開く／空の状態の「記録する」／検証／作成で service に渡る値（日時が「今」なら null）／送るときの文字列／同じ入力の送り直しで同じ id・入力を変えたら別の id／編集で変えた値と保存／削除の確認／失敗の3通りの文言が主ボタンの上に出て入力が残る／手入力の行だけ押せる・ラベル／保存中は閉じない／文字 2.0・幅 320・ダーク

**完了条件**
- [ ] テストが通る。プレビュー関数。`fvm flutter analyze`・`fvm flutter test` の全体が通る

### Task 5: 食事のシートと食事のタブ（Mobile）

1. `showMealRecordSheet(BuildContext context, {MealRecord? editing, String? initialMealType})`
   - 欄: 区分（`FcSegmentedControl`。既定は `initialMealType`、無ければ `defaultMealTypeAt(DateTime.now())`）、内容（任意・複数行）、写真（3枚まで。`form_card.dart` の `PhotoTiles` の形。追加は `StorageService.showImagePickerDialog`）、日時、「トレーナーにも送る」（作成のときだけ）
   - 検証: 内容か写真のどちらか。主ボタンのとき写真の欄の下に出す
   - 写真: 保存のときに1枚ずつ `RecordPhotoStorage.upload`。上がったパスは写真ごとに覚え、送り直しで使い回す。1枚でも上がらなければ記録しない（写真の失敗の文言）
   - 作成 `createMeal(imagePaths: …)`／送る `sendToTrainer(text: mealTagText(draft), imagePaths: …)`
   - AI 推定（`aiFeaturesEnabledProvider` が true のときだけ「AI で推定」。内容か写真があるとき押せる）
     - 写真を `uploadForEstimate`（同じ写真は使い回す）→ 推定（写真があれば `photo`、無ければ `text`）→ 確認（`MealEstimationConfirmView`。主ボタン「この内容で記録する」／送るとき「この内容で送る」。「送信される内容」の見出しは出さない）。推定中は「推定しています…」で入力を固める
     - 推定の失敗はシートの中の `FcInlineNotice.error`（`mealEstimationErrorText`）。入力は残し、そのまま「記録する」もできる
     - 推定ありの記録: 写真は推定用のパスのまま（上げ直さない）、`mealEstimationColumns` の列を `estimateColumns` に。送るときは `mealEstimationMetadata` を metadata に
     - 確認から戻る・閉じる・破棄: 記録に使っていない推定用の写真を消す（今のチャットと同じ）
   - 編集: 区分・内容・写真（外す・足す）・日時。推定の値は読むだけで出す（今のカードの書き方）。編集では推定しない
   - 破棄（閉じる）: 上げたが記録に使っていない写真（通常・推定用）を消す
   - 削除: `deleteRecord(imagePaths: 記録の写真)`
2. 食事のタブ: 先頭に「食事を記録」、空の状態の「記録する」、`MealCard` は直接記録の行だけ押せる（矢印か押せることが分かる形。写真のタップは今のまま写真を開く）、メッセージの行に「メッセージから」。静的なプレビューの文言・`onOpenMessages` の受け渡しも直す
3. 既存のテスト（`meal_record_screen_test.dart` の空の状態など）を直す

**テスト**（`FakeRecordWriteService`・`FakeRecordPhotoStorage`・偽の推定）: 検証／写真の上げ・使い回し・1枚失敗で記録しない／推定の流れ（成功・失敗・戻ると推定用の写真を消す）／推定ありの列／送るときの文字列と metadata／編集で写真を外す／破棄で写真を消す／削除／行が押せるのは手入力だけ・ラベル／文字 2.0・幅 320・ダーク

### Task 6: 運動のシートと運動のタブ（Mobile）

1. `showExerciseRecordSheet(BuildContext context, {ExerciseRecord? editing})`
   - 欄: 種類（筋トレ・有酸素。既定は筋トレ）、内容（任意）、時間（分・任意・1以上の整数）、消費カロリー（kcal・任意・1以上の整数）、日時、「トレーナーにも送る」（作成のときだけ）
   - 編集で、行の種類が筋トレ・有酸素以外なら、その種類（`exerciseTypeLabel`）も選択肢に足して選んだ状態で出す
   - 作成・送る（`exerciseTagText`）・編集・削除は体重と同じ
2. 運動のタブ: 先頭に「運動を記録」、空の状態の「記録する」、直接記録の行だけ押せる（ワークアウトの完了の行は押せない）。メッセージの行の「メッセージから」は今のまま。プレビューの文言・`onOpenMessages` も直す
3. 既存のテストを直す

### Task 7: リマインダーの通知から記録のシートを開く（D7。Mobile）

1. `NotificationNavigationRequest` に `OpenRecordSheet({required RecordKind kind, String? mealType})`。記録のリマインダー: 体重 → `OpenRecordSheet(weight)`、朝食・昼食・夕食 → `OpenRecordSheet(meal, mealType: breakfast…)`、運動 → `OpenPlanTab`（今のまま）
2. `MainScreen`: `OpenRecordSheet` で記録のタブ（体重 1・食事 2）に移り、フレームのあとで `showWeightRecordSheet`／`showMealRecordSheet(initialMealType:)` を開く。記録のシートがもう開いていれば（入力ありで残っている）、新しく開かない
3. 使われなくなった `OpenMessagesWithDraft`・`ReminderKind.messageDraft`・`MessageScreen.initialDraft` などは、ほかで使われていなければ消す
4. テスト: `notification_navigation_provider_test.dart`（体重・食事 → `OpenRecordSheet`、運動 → プラン）、`main_screen_test.dart`（通知でタブが変わりシートが開く／開いているシートがあれば二重に開かない）

### Task 8: Web の2か所

1. 体重の「最近の記録」: `src/lib/supabase/getWeightRecords.ts` の select に `source` を足して返す、`src/types/client.ts` の `WeightRecord` に `source?: 'manual' | 'message' | 'healthkit'`、`src/lib/weight/weightRecordSelectors.ts` に `weightRecordComment(record)`（`source === 'message'` のときだけ先頭の数字と kg を今の正規表現で消す。ほかは前後の空白を除くだけ。空なら null）、`WeightTab.tsx` はそれを使う
2. `src/components/message/RecordSidePanel.tsx` の空の状態の文言を「メッセージで記録を送ると、ここに表示されます」に
3. テスト（`weightRecordSelectors.test.ts`）: 直接記録の「2回目」が欠けない／メッセージの「65.2kg 朝イチ」→「朝イチ」／null・空
4. `fit-connect/` で `npx -y pnpm@10.32.1 install --frozen-lockfile`（node_modules が無い）、`npx -y pnpm@10.32.1 vitest run <ファイル>`、全体の `npx -y pnpm@10.32.1 test`、型の確認（`npx -y pnpm@10.32.1 exec tsc --noEmit`）、lint

### Task 9: 通しの確認（コントローラー）

- iOS・Android の QA（`dev_login.json` 付きのビルド、隔離した Supabase のスタックに 5.14 の migration を当てた状態）。作成・送る・編集・削除・日時・推定・失敗（kong を止める）・大きな文字・ダーク・リマインダーの通知から
- Web の QA（体重のタブの最近の記録・会話の記録ログの空の文言）

### Task 10: docs・PR（コントローラー）

- 設計書の状況、`docs/tasks/IMPLEMENTATION_TASKS.md`（10.2）、`docs/tasks/lessons.md`、Mobile の CLAUDE.md（記録の画面の説明）
- `git reset --soft` で1コミットにまとめ、push、PR
