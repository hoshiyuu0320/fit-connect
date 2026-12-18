# Lessons - 過去の失敗と学び

## 記録ルール

- バグを解決したら、ここにパターンと対策を追記する
- 設計上の判断ミスや整合性の注意点も記録する
- 同じ失敗を繰り返さないための知見をまとめる

## 日付比較のタイムゾーン問題

- **発生箇所**: GoalAchievementChart（目標達成率推移グラフ）
- **症状**: 体重進捗率が実際の記録と連動せず、古い値のまま固定される
- **原因**: `new Date(record.recorded_at)` と date-fns の interval（ローカルタイム）を直接比較すると、JST(UTC+9) のレコードが期間境界で正しく振り分けられない
- **対策**: Supabase の `recorded_at` をフィルタする際は `recorded_at.split('T')[0]` の文字列比較を使う（report/page.tsx と同じパターン）。`new Date()` 同士の比較は避ける

## SleepRecord 設計時の知見（タスク 1.3）

- **recorded_date は DATE 型 + String 表現**: Mobile側でも `String "YYYY-MM-DD"` で扱い、`DateTime` 比較は禁止。`jstDateKey()` ヘルパーで一貫処理
- **UPSERT 戦略**: 手動評価と HealthKit 客観データを混在させる場合、ペイロードに**含めないフィールドを保持する** UPSERT が必要。Supabase の `.upsert(... onConflict: '...')` で実現
- **Supabase Trigger関数名**: 既存トリガは `update_updated_at_column()`（`set_updated_at` ではない）。新規テーブルでも踏襲すること
- **Sleep カラーは AppColorsExtension に追加**: `sleepStageDeep/Light/Rem/Awake` をライト/ダーク両preset対応。`AppColors` 直定数より ThemeExtension パターン優先

## エラー状態のUX原則（タスク 1.3）

- カードの error state は **ヘッダー構造を保持**してカードらしさを残す（テキスト1行のみは視認性が低い）
- **リトライ導線**を必ず提供（該当 provider を `ref.invalidate()`）
- 関連: `lib/features/sleep_records/presentation/widgets/sleep_summary_card.dart` `_ErrorBody`

## モノレポ移行（2026-04-26 完了）

- **背景**: Web (`fit-connect`) と Mobile (`fit-connect-mobile`) を独立リポジトリで運用していたが、同一 Supabase 共有・1セッションで両方を統括したい等の理由でモノレポ化
- **戦略**: `git subtree add --prefix=fit-connect-mobile mobile-origin develop/1.0.0`（フル履歴保持）→ Web側ファイルを `fit-connect/` サブディレクトリへ `git mv` → 親レベル CLAUDE.md/.claude/docs を統合 → main を develop で上書き force push
- **トラップ**:
  - **subtree 取り込み元は default branch を確認**: mobile は `main` ではなく `develop/1.0.0` が事実上の運用ブランチだった（main は古い）。Web も同様で main は Initial commit のみ、develop に122コミット
  - **Vercel の Production Branch と実際のデプロイ元の不一致**: Production Branch は main 設定だが、実際の本番 deploy は Mar 14 の develop スナップショット凍結（main へ push されてなかった）。移行を機にこの歪みを解消
  - **Default branch を別運用ブランチに変更してあると、リポジトリ整理時にそれが削除できない**: GitHub の default branch を main に切り替える操作が必要（develop 削除前）
  - **Supabase の `_remote_schema.sql` は完全スキーマダンプ**: 両プロジェクト両方にあるからといって両方を採用してはいけない（時系列で新しい方を採用、古い方は破棄）
- **意図せず混入したもの** (.gitignore 追加候補): `.superpowers/brainstorm/*/.server.pid` 系、`.claude/skills/*/scripts/__pycache__/*.pyc`
- **移行詳細手順書**: `docs/tasks/2026-04-26-monorepo-migration.md`
- **未完のフォローアップ**: `docs/tasks/2026-04-26-monorepo-migration-followups.md`

## バックグラウンド同期の戦略選定（タスク 1.4）

- **`workmanager` を見送った理由**:
  - iOS の `BGAppRefreshTask` / `BGProcessingTask` は OS が裁量で実行するため、最短でも数時間に1回・最悪は数日に1回しか起動しない（ヘルスケアの即時性とミスマッチ）
  - 両プラットフォーム共通の native 設定（`AppDelegate.swift` 修正、`MainActivity.kt` 修正、トップレベル callback の dispatch 制約）が必要で、リグレッション影響範囲が大きい
  - 体重・睡眠は1日1回〜数回程度しか変動しないため、フォアグラウンド復帰時の同期で十分鮮度を保てる
- **採用した戦略**: `Timer.periodic(60min)` + アプリ resume 時 `lastSyncAt > 1h` で再同期。両者とも `_AuthLoadingScreenState` に集約 (`lib/app.dart`)
- **冪等性の確保**: `_isResumeSyncing` フラグで resume 経路の二重起動を防止。`_sync()` 自体は SharedPreferences の status (idle/syncing/success/error) で進行中を可視化するが、Riverpod レベルの mutex は省略（同期内部処理は body の異常系 try/catch で完結する設計）
- **リトライポリシー**: `_runWithRetry()` で `_syncWeight` / `_syncSleep` 各々独立に最大3回（初回 + 2リトライ、1s/2s 指数バックオフ）。体重と睡眠の片方失敗でも他方は完了させ、`lastSyncAt` は両方成功時のみ更新
- **エラー通知**: `flutter_local_notifications` で固定 ID=9001（連続失敗時に通知トレイが膨張しない）、メッセージは120字で省略
- **iOS/Android 以外（macOS/Web）のガード**: `health_sync_provider` 側で `kIsWeb || (!iOS && !android)` を判定し `showSyncErrorNotification` をスキップ。サービス内部の二重ガードは省略

## AI Meal Estimation Stage 1（タスク 2.1 + 2.2、2026-05-03 完了）

### Supabase Database Webhook の payload に jsonb カラムが含まれない罠

- **症状**: `messages.metadata jsonb` を追加して Edge Function (`parse-message-tags`) でそれを参照しても、webhook payload では `metadata = undefined` になり meal_record が NULL PFC で作られた
- **原因**: Database Webhooks の column filter のデフォルト挙動が新規追加カラムを自動で含めない（プロジェクト初期化時の filter config がレガシー）
- **対策**: webhook handler 内で `record.id` を使って `messages` テーブルから `metadata` を **再フェッチ** する。webhook payload は trigger 通知だと割り切り、必要なフィールドは SELECT で取り直す方針で固定
- **関連**: `supabase/functions/parse-message-tags/index.ts`

### `supabase functions_client` は非 2xx で例外を throw する

- **症状**: Edge Function が 403 や 429 を返したとき、Mobile 側のエラーハンドリングが `network` エラーに collapse して原因が特定できなくなる
- **原因**: `functions_client 2.5.0` の `invoke()` は `Response { status, data }` を返すのではなく `FunctionException` を **throw** する。`response.status` チェックでは到達不能
- **対策**: `try { await client.functions.invoke(...) } on FunctionException catch (e) { /* e.status, e.details を読む */ }` パターンを使う。`e.details` に Edge Function 側で `JSON.stringify` した body が入っている
- **関連**: `lib/features/meal_records/data/meal_estimation_api.dart`

### Claude Haiku 4.5 が JSON をコードフェンスで包むことがある

- **症状**: `JSON.parse(response.content[0].text)` が `Unexpected token \`` で失敗する
- **原因**: モデルが ` ```json\n{...}\n``` ` 形式で返すケースがある（プロンプトで明示しても発生）
- **対策**: parse 前に `extractJson()` ヘルパーで先頭末尾の ` ``` ` / ` ```json ` を strip する。正規表現で `^```(?:json)?\s*\n?` と `\n?\s*```$` を順次除去
- **関連**: `supabase/functions/estimate-meal-nutrition/index.ts`

### Anthropic API は credit balance が 0 だと API キー有効でも 400 を返す

- **症状**: HTTP 400 `Your credit balance is too low to access the Anthropic API. Please go to Plans & Billing to upgrade or purchase credits.`
- **対策**: Anthropic Console の Plans & Billing で **Auto Reload** を設定（残高が閾値を下回ったら自動課金）。本番運用では必須
- **副次**: workspace を分けるなら API キーも別ワークスペースで発行し、Supabase Secrets と紐付ける

### Riverpod AsyncValue ゲート系 UI のフラッシュ問題

- **症状**: `aiFeaturesEnabledProvider` (AsyncValue) で「pro なら AI 呼出 / free なら既存挙動」を分岐したい場合、未 resolve のまま loading フェーズに切り替えてしまうと free プランで一瞬だけ「AI推定中…」が出るフラッシュが発生する
- **試行錯誤**:
  1. ❌ 同期 `ref.read()` で `cached.hasValue && cached.value == false` 早期 return → provider が未 resolve だと素通りしてフラッシュ発生
  2. ❌ `initState` で `ref.read(provider)` 先行フェッチ → タップが速いと resolve 前に await 開始でフラッシュ発生
  3. ✅ **loading フェーズへの遷移は `aiEnabled == true` 確定後**にする。input フェーズのまま `await ref.read(provider.future)` で resolve を待ち、`true` のときだけ `setState(_phase = loading)`
- **教訓**: AsyncValue ゲートで分岐するときは、**ゲート結果が確定するまで UI 状態を変えない**。`AsyncValue.when` で UI を直接組むパターンが使えない場合（命令的フロー）も同じ原則を守る
- **関連**: `lib/features/messages/presentation/widgets/structured_tag_form.dart` `_handleInsert`

### Subscription gate を B2B2C で組むときの認証チェーン

- **背景**: クライアントには課金 UI を一切持たせず、トレーナーの `subscription_plan` を継承するモデル（FIT-CONNECT のビジネス要件）
- **チェーン**: `auth.uid()` → `clients.user_id` → `clients.trainer_id` → `trainers.subscription_plan`
- **RLS の罠**: クライアントが自分のトレーナーの subscription_plan を SELECT できる必要がある。FIT-CONNECT の `trainers_select_all USING (true)` ポリシーがすでにこれを許可していたので追加対応不要だったが、新規プロジェクトでは要注意（2026-11-28 の 5.13 で、顧客が担当トレーナーの行を読むのは `trainers_select_client_trainer` になった。今の Mobile はプランを clients から判定し、trainers のプランは読まない）
- **関連**: `lib/features/subscription/providers/ai_features_enabled_provider.dart`

### Anthropic 構造化出力の totals 不整合

- **症状**: Claude に `foods[]` と `totals` を同時に返させると、`totals.calories` が `sum(foods[].calories)` と一致しないケースがある（モデルの算術ミス）
- **対策**: validator で `foods` から totals を **再計算して上書き**。Claude の totals は捨てる（食品レベルの推定だけ信用する）
- **関連**: `supabase/functions/estimate-meal-nutrition/index.ts`

### 残タスク（フェーズ 2 続き）

- **Stage 4**: 食事アプリスクショ画像分析（タスク 2.5）
- **2.4 任意項目（バックログ）**: 手入力 #食事 送信の自動推定 / 推定履歴・精度フィードバックUI
- **インフラ**: Stripe 連携で `trainers.subscription_plan` を自動更新（フェーズ 7 想定）

## 「AI推定」ボタンの明示化と責務分離（タスク 2.4(a)、2026-05-31 完了）

### 「食事記録画面への追加」が実は別物だった — 既存アーキテクチャ確認の重要性

- **背景**: タスク定義は「食事記録画面への『AI推定』ボタン追加」だったが、調査の結果 `MealRecordScreen` は**閲覧専用**で入力導線が一切なく（`meal_records_provider` の `addRecord`/`updateRecord` はUI未配線）、食事記録の作成は**メッセージ #食事 タグ経由のみ**だった
- **判断**: 記録画面に直接入力UIを新設すると「食事記録はトレーナーとのメッセージ経由で作る」というプロダクトモデルを変えてしまう。ユーザー確認の上、**記録画面は閲覧専用のまま維持し、AI推定をメッセージ #食事 タグフォーム内の明示ボタンとして分離**する最小スコープに決定
- **教訓**: タスク文言を額面どおり受け取らず、まず既存フローを調査してから方針を確定する。「画面に〇〇を追加」が、その画面に前提機能が無いために実質「新機能の新設」になるケースがある

### 暗黙分岐ボタンの責務分離

- **症状になりかけた設計**: 「挿入」1ボタンが、Pro+入力ありの時だけ暗黙でAI推定→確認に分岐していた（押すまで挙動が読めない）
- **対策**: `_handleInsert`（暗黙分岐, async）を `_handleInsert`（テキスト挿入のみ, 同期）と `_handleEstimate`（AI専用, async）に分割。UIも Pro では「AI推定」主＋「AIなしで挿入」副の2ボタンに分離。「ボタン＝1つの明確な動作」に
- **フラッシュ対策**: ボタン構成を `ref.watch(aiFeaturesEnabledProvider).maybeWhen(data: e=>e, orElse: ()=>false)` で出し分け、**未解決時は保守的に free 版を表示**。既存「AsyncValueゲートは結果確定までUIを変えない」原則の踏襲
- **関連**: `lib/features/messages/presentation/widgets/structured_tag_form.dart`

### ios-simulator-qa スキルの制約（このセッションでの実情）

- **症状**: `ios-simulator-qa` スキルは `mcp__computer-use__*` ツール前提だが、当セッションには computer-use MCP が未登録（利用可能MCPは supabase / Google系のみ）、`idb` も未インストール。→ **シミュレータへのタップ/入力の自動操作が不可**。加えてアプリ未ログイン（認証情報は手入力依頼が必要）
- **代替で確保した検証**: `fvm flutter run` での**ビルド成功 + アプリ起動成功**、`fvm flutter analyze`（対象ファイル No issues）、`xcrun simctl io <udid> screenshot` での画面キャプチャ確認。対話的UI検証（ボタン表示・無効化・推定フロー）は未実施として正直に区別して報告
- **補完策**: UI変更時はプレビュー関数（`@Preview`）を必ず追加し、provider依存UIは override で状態を再現（`previewMealTagFormPro` で `aiFeaturesEnabledProvider.overrideWith((ref) async => true)`）。`flutter widget-preview` で視覚確認の手段を残す
- **スキル内の旧パス**: skill本文のプロジェクトルートが旧構成 `/Users/hoshidayuuya/Documents/FIT-CONNECT/...` のまま。実際は `/Users/hosidayuya/Documents/work/fit-connect/fit-connect-mobile`、Flutter は fvm 3.41.9 pinned。スキル更新候補

## 食事アプリ スクショ取り込み（タスク 2.5、2026-05-31 完了）

### 既存の画像推定インフラを「OCR的読み取り」に転用 — プロンプトだけ分岐

- **方針**: 料理写真推定（2.3）とスクショ読み取りは、画像をURLで Claude Vision に渡す配管が**完全に同一**。違いは「推定する」vs「画面の数値を読み取る」というタスク性質だけ。→ Edge Function に `input_kind='screenshot'` を足し、**システムプロンプトのみ分岐**（`SCREENSHOT_SYSTEM_PROMPT`）。モデル（sonnet）・サブスクゲート・レートリミット・アップロード・confirm UI・webhook はすべて流用
- **教訓**: 新機能でも「データフローのどこが本当に違うのか」を見極めると、差分を1点（プロンプト）に閉じ込められる。配管を再発明しない

### `source` カラムの CHECK 制約に既存意味があり流用不可 → 新カラム

- **罠**: `meal_records.source` は `manual`/`message`（記録の**作成経路**）の CHECK 制約付き。AI推定の**入力経路**（text/photo/screenshot）を入れたくなるが、意味が違ううえ制約に弾かれる
- **対策**: 新カラム `ai_source text`（CHECK なし、`screenshot:<可変app名>` を許容）。`metadata.meal_estimation.source` は従来 webhook で読み捨てていたので、ここで初めて永続化。`vision`→`photo` に改称し意味を明確化（過去データ未保存のため安全）

### 確認画面で totals を再構築すると `appName` が落ちる（計画の見落としを実装者が検出）

- **症状**: confirm 画面はユーザーが合計値を編集できるため、送信時に `MealEstimationResult(foods:..., totals: _editableTotals!)` を**作り直す**。ここで `appName` を渡し忘れると、chat_input 側の `estimation.appName` が常に null になり `source` が `screenshot:<app>` にならず機能が無効化される
- **対策**: 再構築時に `appName: _estimation!.appName` を明示的に引き継ぐ。**「オブジェクトを部分的に作り直す箇所」は新フィールド追加時の漏れポイント** — copyWith が無いモデルは特に注意
- **関連**: `structured_tag_form.dart` `_handleSendWithEstimation`

### Pro 限定UIは AsyncValue ゲートで保守的に出し分け（2.4(a) の踏襲）

- スクショ取込モードのセグメント切替は `aiFeaturesEnabledProvider.maybeWhen(data: e=>e, orElse: ()=>false)` で**未解決時は非表示**。さらに `_handleEstimate` 内で再確認、`_buildPreviewActions` の `!aiEnabled` 早期 return で三重に防御。free ユーザーに screenshot UI が一瞬も漏れない

### サブプロジェクト固有エージェントは親レベルから呼べない

- **症状**: `flutter-ui` / `riverpod`（`fit-connect-mobile/.claude/agents/`）は**親ディレクトリの Agent ツールからは未登録**でエラー。利用可能なのは `general-purpose` / `explore` / `supabase` / `plan` 等のみ
- **対策**: Mobile 実装の委託は `general-purpose` に、fvm/Flutter 制約（`fvm flutter` 必須・3.41.9 pinned・lucide_icons）をプロンプトで明示して渡す

### Edge Function は deno 未導入環境で構文検証できない

- ローカルに deno が無く `deno check` 不可。`// @ts-nocheck` 付きのため型検証も限定的。→ **デプロイ前に deno check を通すこと**を必須化（QA/デプロイ手順に明記）。実装中はコード全行の目視確認で代替

### スクショ推定では totals の「foods 再計算」が画面の合計PFCを潰す（2026-06-01 修正）

- **症状**: PFC が写ったスクショを渡しても `meal_records` の protein_g/fat_g/carbs_g が常に 0。calories は入る
- **原因**: `validateEstimation` が **totals を foods（食品ごと）から再計算**する設計（料理写真ルート用の「Claude の totals 不整合への防御」）。あすけん等の食事リスト画面は **food 単位の PFC を出さない**（PFC は画面上部の合計バー/数値）。モデルは food 配列の PFC を 0 で返し、合計を再計算すると画面の合計PFCも 0 に潰れる
- **対策**: `validateEstimation(raw, trustTotals)` を追加。`input_kind='screenshot'` のときは **totals をモデル値（画面の合計）採用**（clamp のみ）、photo/text は従来どおり再計算。あわせてプロンプトで「合計 P/F/C のグラムを必ず totals に入れる／totals を 0 のままにしない」を明示
- **教訓**: 「読み取り（OCR的）」タスクと「推定」タスクで totals の信頼源が逆（前者=画面の合計が真、後者=食品ごとの推定の合計が真）。同じ関数を流用するなら入力種別で分岐する
- **副次**: PFC が画面に無いスクショ（カロリー/食品だけ）は 0 のまま正しく返る（捏造しない）。UI 側で「PFCが写ったスクショを添付すると精度が上がる」ヒントを出して運用で補う

### 複数スクショの整合性は Claude に判定させ非ブロッキング警告（2026-06-01）

- **要件**: PFCの画面と食べ物の画面を別々に添付したとき、それらが噛み合わない（別の食事/別日）と「組み合わせ正しい？」と警告したい
- **実装**: スクショは元々まとめて1リクエストで Claude に渡すので、レスポンスに `warning: string|null` を追加。プロンプトで「2枚以上のとき同じ食事か・`P×4+F×9+C×4 ≒ kcal` が噛み合うかを見て、不整合なら短い指摘文、問題なければ null、1枚なら常に null」と指示。確認画面に**非ブロッキングの警告バナー**（アンバー、送信は可能）
- **設計判断**: per-image の構造化出力は作らず、合算結果＋Claude の総合判定だけで足りる（YAGNI）。warning は送信前の助言なので DB 保存しない

## lucide_icons が新Flutter(IconData final化)でビルド不可（2026-05-31）

- **症状**: `flutter run`(iOS) が `lucide_icons-0.257.0/lib/src/icon_data.dart:3: Error: The class 'IconData' can't be extended outside of its library because it's a final class.` で失敗。Xcodeログ末尾は `keyWindow` deprecated 等の警告ばかりで真因が埋もれる。`flutter build ios --debug --simulator 2>&1 | grep -i "error:"` で抽出するのが速い
- **原因**: Flutter 3.44.0 で `IconData` が `final class` 化。`lucide_icons` は `class LucideIconData extends IconData` で継承しており継承不可に。`lucide_icons` は pubspec が `sdk: ">=2.12.0 <3.0.0"`（Dart2系）で実質メンテ終了、最新 0.257.0 でも修正なし。アプリ側は50ファイル・81種を `LucideIcons.xxx` で使用中
- **対策（採用）**: ローカル vendor + パッチ。`fit-connect-mobile/third_party/lucide_icons/` にコピーし、(1) 自動生成 `lib/lucide_icons.dart` の `const LucideIconData(0xYYYY)` を `IconData(0xYYYY, fontFamily: 'Lucide', fontPackage: 'lucide_icons')` に一括 sed 置換、(2) 壊れた `lib/src/icon_data.dart` を空(コメントのみ)化＋import削除、(3) vendor pubspec の sdk を `<4.0.0` に緩和、(4) アプリ pubspec に `dependency_overrides: lucide_icons: { path: third_party/lucide_icons }`。アプリ50ファイルは無変更で `LucideIcons.xxx` API 互換のままビルド成功(EXIT 0)
- **トレードオフ/今後**: 放置気味パッケージを vendor として抱えた状態。長期的には active な後継 `lucide_icons_flutter`(^3.x) 移行が本筋（アイコン名差異の照合が必要なため今回見送り）
- **横展開**: Flutter SDK 更新時、`IconData`/`Color` 等を `extends` する古いパッケージは同様に壊れる。`flutter upgrade` を安易に勧めない方針とも整合
- **再発モード（2026-06-19, 別マシン継続時に再発）**: vendor パッチ自体は健全（`third_party/lucide_icons/lib/lucide_icons.dart` は `IconData(...)` 直書き、壊れた `src/icon_data.dart` は未 import の死にコード）でも、**`pubspec.lock` が `source: path` → `source: hosted`（pub.dev 0.257.0）に巻き戻る**と、ビルドが `.pub-cache` の壊れた本家版を読みに行き同じ `IconData can't be extended` で失敗する。`pubspec.yaml` の `dependency_overrides: lucide_icons: { path: ... }` は無傷なので、**`flutter pub get` で lock を `source: path` に再生成**すれば解消（`git diff pubspec.lock` で hosted への巻き戻りを確認できる）。別マシンへの環境移動・`flutter pub upgrade`・マージ後はこの lock 巻き戻りを最初に疑う。※このマシンは `flutter` 3.44.0 直（fvm ではない）

## develop の生成物 (package-lock.json / .g.dart) が feature ブランチへ漏れ出す（2026-06-28）

- **症状**: `feature/*` で作業中、`git status` に `fit-connect/package-lock.json` や Mobile の `*.g.dart`（Riverpod 生成物）が変更として出る。中身は develop 側で、`package.json` は feature のまま（例: `vitest` 未導入）なのに `package-lock.json` の `root.devDependencies` だけ `vitest` を含む、という **package.json と lock の不整合**になる。上の pubspec.lock 巻き戻りと同じ「生成物のブランチ間漏れ」族
- **原因**: `develop/<version>` ⇄ `feature/*` のブランチ往復後に `npm install` / `build_runner` を流す、または別マシン・別セッションで develop をチェックアウトした生成物が working tree に残るため。コードの意図的変更ではなくツール再実行・ブランチ往復の副産物。`vitest` は develop/1.0.0 の PR #55（サマリータブ再編, c1b52b2 / 3dbc794）で導入され、現 feature ブランチには未取り込みだった
- **診断**: 生成物・lock の差分を「npm install の結果」と即断しない。`git diff --numstat origin/develop/<version>:<path> -- <path>` で develop と完全一致しないか確認（完全一致＝漏れ出し）。`git log -S <pkg>` で依存追加コミットが出ても `git merge-base --is-ancestor <commit> HEAD` で現ブランチの先祖か必ず確認する
- **対処**: 漏れ出しと判断したら `git restore <files>` で破棄してからコミットする
- **横展開**: pubspec.lock と同根。生成物・ロックファイルはブランチ往復で漏れるものとして、コミット前に develop との差分を必ず確認する

## Supabase Auth の Custom SMTP 導入（Resend）でハマった4点（2026-08-13）

- **背景**: モバイルのログインが `over_email_send_rate_limit` (429) で失敗。Supabase 組み込みメールは全無料プロジェクト共有で **1時間2通**、ダッシュボードから引き上げ不可。制限は**プロジェクト単位**なので `user+1@gmail.com` のエイリアス変更では回避できない。Resend を Custom SMTP として接続し `noreply@fit-connect.app` から送る構成に変更した
- **落とし穴1: DNS を入れただけでは Resend は Verified にならない**。4レコード（MX/SPF/DKIM/DMARC）が `dig` で正しく引けていても、Resend の Domains 画面で **Verify を明示実行**するまで未検証のまま。この状態で送信すると Resend が SMTP レベルで `550 The domain is not verified` を返し、アプリには `500 unexpected_failure / Error sending confirmation email` として届く。**未検証は API キー作成画面の Domain ドロップダウンにドメインが出ないことでも判別できる**（この兆候を見逃して500まで進めてしまった）
- **落とし穴2: `signInWithOtp` はユーザーの新旧でテンプレートが変わる**。auth_logs の `mail_type` が既存ユーザー = `magic_link`、**新規ユーザー = `confirmation`**。Magic Link だけ日本語化すると、最も重要な新規オンボーディング導線だけ英語のデフォルトメールが届く。**両方（`magic_link.html` / `confirmation.html`）を用意すること**
- **落とし穴3: Custom SMTP を有効化しても上限は解放されない**。デフォルトが 2通/時 → **30通/時 に変わるだけ**。Authentication → Rate Limits で別途引き上げが必要（100通/時に設定。Resend 無料枠が 100通/日 なのでそれ以上は無意味）
- **落とし穴4: Email OTP expiration のデフォルト 86400 秒（24時間）はセキュリティ警告対象**。`get_advisors` の `auth_otp_long_expiry` が「1時間未満を推奨」と検出する。3600 に変更して解消。**メール本文に有効期限を書くならこの値と必ず突き合わせること**（テンプレートに「1時間」と書きながら実態24時間だと嘘になる）
- **診断の教訓**: SMTP 障害は **auth_logs に Resend からの生の SMTP エラーがそのまま入る**。`query_logs` で `source='auth_logs'` を引けば一発で原因が出るので、設定を推測でいじらない
- **クリック追跡は必ずオフ**: 有効だとリンクが追跡URLに書き換えられ、企業のメールセキュリティスキャナの事前アクセスでマジックリンクのワンタイムトークンが消費される。Resend では Tracking Subdomain 空欄で無効のまま
- **設計書**: `docs/superpowers/specs/2026-08-10-supabase-custom-smtp-design.md`（手順・DNS値・ロールバック手順）

## GoogleService-Info.plist が Xcode 未登録で Firebase が初期化されない（2026-08-15）

- **症状**: 実機で通知を ON にしても「設定できませんでした」。起動ログに `⚠️ Firebase/通知初期化エラー: [core/not-initialized]`、以降すべての Firebase 呼び出しが `[core/no-app] No Firebase App '[DEFAULT]' has been created`。FCM トークンが取れず `device_tokens` に登録されない
- **原因**: `ios/Runner/GoogleService-Info.plist` は**ディスク上に存在し git 管理下にもあり BUNDLE_ID も正しい**が、`Runner.xcodeproj/project.pbxproj` に **PBXFileReference も Copy Bundle Resources 登録も一切無い**。よって `.app` に同梱されず、引数無しの `Firebase.initializeApp()`（バンドル内 plist を読む）が失敗する。`develop/1.0.0` を含む全ブランチで同じ状態だった
- **診断**: 「plist があるか」ではなく **`grep -c "GoogleService-Info" ios/Runner.xcodeproj/project.pbxproj`** で登録有無を見る。0 なら未同梱
- **対策（採用）**: `lib/firebase_options.dart` を追加し `Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform)` に変更。バンドル同梱に依存しなくなる。`firebase`/`flutterfire` CLI 未インストール＋ブラウザログインが必要だったため、CLI 生成物と同じ構造・同じ値を `GoogleService-Info.plist` と `android/app/google-services.json` から手書きした
- **二次障害（重要）**: 修正して初めて `NotificationService.initialize()` が実際に走るようになった結果、内部の `getInitialMessage()` が APNs トークン到着を待って解決せず、`await` していた `main()` が `runApp()` に到達せず **iOS シミュレータで画面が真っ白**になった。修正前は `Firebase.initializeApp()` が即例外で `initialize()` 自体が動かず露見していなかった
- **対策2**: `unawaited(NotificationService.initialize())` に変更。リスナー登録のみで初回フレームに必要な処理は無く、例外は `initialize()` 内で捕捉済み。起動描画をプッシュ通知初期化に依存させない
- **教訓**: 「初期化が例外で握り潰されている」バグを直すと、それまで実行されていなかった後続コードが初めて走る。**修正後は必ず起動〜描画まで通しで確認する**（ログの成功行だけでなくスクリーンショットまで）
- **三次障害（実機）**: Firebase が初期化されるようになった実機で、今度は `[firebase_messaging/apns-token-not-set]` が発生し `device_tokens` の行が 0 件のまま。UI は「通知を設定できました」と表示していた
- **原因3**: iOS の `getToken()` は APNs トークンが FIRMessaging にセットされている必要がある。`requestPermissionAndRegister()` が `requestPermission()` 直後に `saveTokenToSupabase()` → `getToken()` を呼ぶため、APNs 登録の往復完了前に叩いて失敗していた
- **対策3**: `_waitForApnsToken()`（iOS のみ、`getAPNSToken()` を最大15秒ポーリング）を追加し、`getToken()` の全呼び出し前に挟む。あわせて `saveTokenToSupabase` を `Future<bool>` 化し、`requestPermissionAndRegister` はその結果を返す（登録できていないのに「設定できました」と出さないため）。`app.dart` の `[App] FCMトークン保存完了` も成否で出し分け
- **教訓2**: **成功ログを信用しない。** `.then((_) => print('完了'))` は、内部で例外を握り潰した失敗時にも「完了」を出す。非同期処理の成否は戻り値で表現し、ログとUIメッセージはその戻り値に従わせる
- **検証の限界**: iOS シミュレータは APNs トークンを取得できないため、FCM トークン登録は**実機でしか検証できない**。シミュレータで確認できるのは Firebase 初期化と起動描画まで。最終確認は `device_tokens` の行数を SQL で直接見る
- ~~**未解決**: `develop/1.0.0` と `feature/auth-custom-smtp` の `Runner.entitlements` に `aps-environment` が無い~~ → PR #78（本ブランチ）のマージで develop にも entitlement が入り解消

## 実機で APNs トークンが届かない問題の最終解決（2026-08-29）

- **真因（2段構え）**: ① firebase_messaging 15.2.10 は UIScene + `FlutterImplicitEngineDelegate` 方式のプラグイン登録に未対応で、`UIApplicationDidFinishLaunchingNotification` observer が発火せず `registerForRemoteNotifications` が一度も呼ばれない（flutter/flutter#185048）。② 16.5.0 へ上げても、scene 接続時のセットアップ末尾が `[FIRMessaging messaging].isAutoInitEnabled` でガードされており、Firebase を Dart 側で初期化する本アプリでは scene 接続時点で FIRMessaging が nil → ObjC の nil メッセージングで偽 → 登録スキップ。`didReinitializeFirebaseCore` も空実装で再登録されない
- **修正**: (a) firebase_messaging ^16.5.0 / firebase_core ^4.13.0 へアップグレード（iOS 最低バージョン 13.0→15.0、Firebase iOS SDK 12.17.0）。(b) `NotificationService.initialize()` 先頭で `setAutoInitEnabled(true)` を毎起動呼ぶ — ネイティブハンドラが `registerForRemoteNotifications` + `ensureAPNSTokenSetting` を発火させる公式 API 経路（プラグイン実装 messagingSetAutoInitEnabled 参照）
- **検証**: 実機 YH で FCM トークン取得 → `device_tokens`（ios/client）と `clients.fcm_token` に同一トークンが保存されたことを SQL で実測確認
- **教訓**: プラグインの「自動でやってくれるはず」の初期化は、アプリのライフサイクル構成（UIScene / 新旧 AppDelegate 方式 / Dart側Firebase初期化）次第で丸ごとスキップされうる。ネイティブの前提条件（誰がいつ registerForRemoteNotifications を呼ぶか）をソースで確認する
- **副次観察**: 起動時に `morningDialogProvider ... disposed during loading` の未処理例外がログに出る（非致命・別件）

## Storage private化（フェーズ8.2、2026-08-30）で踏んだ罠

### storage.objects ポリシーのサブクエリ内で無修飾 `name` が内側テーブルに解決される（実バグ・RLSテストが検出）

- **症状**: `message_photos_select_participants` の「担当トレーナー閲覧」「クライアントがWebフォルダ閲覧」分岐が一切マッチせず、本人の自フォルダ以外が見えない
- **原因**: ポリシー式の `EXISTS (SELECT 1 FROM public.clients c WHERE … (storage.foldername(name))[1] …)` で、無修飾の `name` が**外側の storage.objects.name ではなく clients.name に解決**される（SQLのスコープ規則どおり。`pg_get_expr` で確認すると `storage.foldername(c.name)` になっていた）。カタログ 2026-07-08 の下書きSQLにも同じ潜在バグがある
- **対策**: サブクエリ内では必ず `objects.name` と修飾する。**RLS ポリシーは書いたら必ず `pg_get_expr(polqual, polrelid)` で実際の解決結果を目視**し、supabase/tests/ の実クエリテストを通す（構文パーサ検証では検出不能）
- **関連**: `supabase/migrations/20260829000000_storage_private_and_policies.sql` / `supabase/tests/storage_policies_rls_test.sql`

### React hooks 入り共有モジュールをサーバー(API Route)から import すると next build だけが落ちる

- **症状**: `tsc --noEmit` / vitest / lint は全て通るのに `next build` が「You're importing a component that needs useState」で失敗
- **原因**: 純関数（パス抽出）と `useStorageUrl` フックを1ファイル（storagePaths.ts）に同居させ、純関数を API Route から import したため、サーバーバンドルに react hooks が混入
- **対策**: サーバーからも使う純関数と、クライアント専用（フック・ブラウザクライアント依存）を**最初からファイル分離**する（storagePaths.ts = 純関数 / signedStorageUrls.ts = 'use client'）。**tsc/vitest が通っても next build までがWebの検証セット**
- **横展開**: 「Web/Mobile共通セマンティクスのヘルパー」を作るときは、Web側は server/client 境界も設計に含める

### CocoaPods は非対話シェルで LANG 未設定だと Encoding::CompatibilityError で落ちる

- **症状**: `pod install --repo-update` が `Unicode Normalization not appropriate for ASCII-8BIT` で失敗（エラーの手前に「terminal encoding UTF-8にせよ」の警告）
- **対策**: `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 pod install …` で実行。新プラグイン追加（今回 package_info_plus）で pod の specs 更新が要る時は `--repo-update` も付ける

### その他（このセッションの環境メモ）

- `supabase start` を Docker Desktop 起動直後に走らせるとハングすることがある（CPU時間ほぼゼロで待ち続ける）。kill → 再実行で正常にイメージ pull が始まる
- 旧モノレポ移行前の `supabase_*_fit-connect-mobile` コンテナが Docker 再起動で自動復活しポートを塞ぐ。`docker stop $(docker ps -q --filter name=fit-connect-mobile)` で停止してから `supabase start`
- claude-in-chrome の接続先 Chrome が**別デバイス**のことがある（localhost:3000 が ERR で LAN IP `http://192.168.1.15:3000` なら届く、が判別サイン）。ただし別オリジンには auth セッションが無い点に注意
- normalize 系のデータ migration は「リモート実測 → 変換regexのシミュレーション → ローカル db reset → リモート push 後の残存件数SQL検証」の順で安全に適用できた（今回: http残存 0 件・外部URL 2 件保全を実測確認）

## セッション表示とカルテ連携（フェーズ8.3①、2026-09-06〜10）で得た知見

### カタログの RLS ポリシー案は実スキーマで裏取りしてから使う

- **症状になりかけた**: `2026-07-08-solution-catalog.md` cat4 課題2 の案 `client_id IN (SELECT id FROM clients WHERE client_id = auth.uid())` は、`clients` に `id` 列が無く（PK は `client_id` で auth.uid() と同一）実行時エラーになる
- **対策**: 既存の同種ポリシー（`weight_records` / `sleep_records` の顧客用は `client_id = auth.uid()`）と `\d` の実スキーマで確認してから書く。カタログは設計意図の参考であって SQL の正本ではない

### RLS テストの anon ケースは「クレーム付き anon」も入れないと偽陰性になる

- **症状**: `sessions_client_select`（`TO authenticated`）のテストで、anon ケースを「JWT クレームを空にしてから `SET LOCAL ROLE anon`」で書くと `auth.uid()` が NULL になるだけで 0 行になり、**ポリシーから `TO authenticated` を外してもテストが通る**
- **対策**: anon ケースは (d-1) クレーム無し と (d-2) **顧客 UUID のクレームを入れたまま anon に切替** の2本立てにし、(d-2) が role 限定を直接検証する。修正後に実際に role 限定を外して (d-2) だけ FAIL することを確認（負のコントロール）
- **副次の罠**: `SET LOCAL request.jwt.claims` はトランザクション内に残るため、先行ケースのクレームを消さずに anon へ切り替えると `TO PUBLIC` の既存ポリシーが通ってしまう

### 導出値を非正規化して保存すると必ずドリフトする

- **症状**: 「何回目のセッションか」を対象セッション集合から算出して `client_notes.session_number` に自動保存する設計にしたところ、過去セッションを後からキャンセルすると以降の番号が繰り上がり、保存済みカルテの番号と衝突しうる（レビューで CONFIRMED）
- **判断**: 参照は `session_id` に一本化し、番号は**列ごと廃止**して表示は `sessions.session_date` から導出（オーナー判断: 「番号は何のために入れていたか分からない。日付が目立てばよい」）
- **教訓**: 「自動で入る値」を DB に書くなら、その値が後から変わらないことを保証できる場合に限る。導出できるものは保存せず表示時に導出する

### 選択肢の非同期取得と「意図した紐づけ」は別に扱う

- **症状**: 「カルテを書く」でカルテ作成を開いたのに、対象セッションの選択肢取得が失敗・未完了だと `session_id = null` のまま無言で保存され、紐づけ忘れ防止という機能の目的が黙って無効化された
- **対策**: (1) 装飾用データ（「カルテ作成済み」ラベル用の別クエリ）の失敗で選択肢本体を落とさない (2) 取得中・失敗を UI に出す (3) `initialSessionId` を指定して開いたのに反映できていない間は保存をブロック。「意図した紐づけが落ちたまま保存できない」を要件として明文化する

### 2箇所から同じ状態遷移を起こすなら UPDATE 自体に条件を付ける

- **症状**: セッション完了（＋チケット消化）をスケジュール画面とワークアウト実施画面の両方から起こせるようにした際、「読んでから書く」ガードだと同時実行でチケットを二重消化しうる
- **対策**: `update({status:'completed'}).eq('id', id).neq('status','completed').select().maybeSingle()` のように**未完了の行だけを更新する条件付き UPDATE** にし、行が返ったときだけ消化へ進む。DB 側で必ず片方しか通らないので、アプリ側の読み取りタイミングに依存しない

### 固定の明色背景にテーマ追従の文字色を載せるとダークモードで消える

- **症状**: カルテ詳細ヘッダー（`AppColors.primary50` 固定背景 + `colors.textPrimary`）がダークモードで白文字が淡青に溶けて読めない。全画面を洗い出すと既存コードにも同型が4箇所（同意ダイアログの AI 枠、ログインのメール送信カード、ヘルスケア同期エラー行、週間ミニカレンダーの完了セル）
- **対策**: 背景を `AppColorsExtension` のテーマ追従トークンにする（`primaryTint` = light primary50 / dark blue900、`primaryTintForeground` = light primary600 / dark primary200 を追加。既存 `accentIndigo` と同じ流儀で fields / constructor / light / dark / copyWith / lerp の6箇所に漏れなく）。**背景と文字のどちらか片方だけテーマ追従**にしない。`@Preview` にダークモード版を並べて目視できるようにする
- **追補（2026-09-12, feature/dark-mode-tint-fixes）**: 残り4箇所（同意ダイアログ AI 枠 / ログインのメール送信カード / ヘルスケア同期エラー行 / 週間ミニカレンダー完了セル）+ MealSummaryCard を修正。緑系・赤系にも同じ流儀で `successTint`（light emerald50 / dark emerald900）・`dangerTint`（light rose100 / dark rose900）を追加。固定の `AppColors.emerald50` / `rose100` は「文字も固定色」の箇所（ステータスバッジ等）が使うので残す
- **枠線も忘れない**: 背景だけテーマ追従にしても、固定の `*100` 枠線（emerald100 / primary100）がダークでは白っぽいリングとして残る。枠線は半透明アクセントオーバーレイ（`AppColors.success.withValues(alpha: 0.3)` 等。既存の `error.withValues(alpha: 0.3)` と同じ）にして両背景に馴染ませる。プレビュー不可の画面（Supabase.instance に触る LoginScreen 等）はカードを別 Widget に切り出して `@Preview` とテストを付ける
- 残り4箇所は別タスク化済み（2026-09-08）


### Edge Function の認証を `SUPABASE_SERVICE_ROLE_KEY` との文字列一致で書くと本番で通らない（2026-09-12）

- **症状**: cron（pg_net）から Vault の旧 service_role キーを `Authorization: Bearer` で送ると、`auto-skip-workouts` が本番だけ 401。Vault のキーはプロジェクト作成時の正規 JWT（role=service_role・ref一致・前後空白なし）で、ローカルでは通っていた。`cleanup-ai-images` も同じ書き方で同様に通らない状態だった
- **原因**: 関数が `authHeader === \`Bearer ${SUPABASE_SERVICE_ROLE_KEY}\`` の文字列一致で判定しており、新 API キー（publishable/secret）を作成済みの本番プロジェクトでは関数に入っている値が Dashboard の旧キーと一致しなかった
- **対策**: Supabase 公式の新キー移行ガイドどおり、cron / pg_net は新 secret キーを **`apikey` ヘッダー**で送り（Bearer で送ると JWT として弾かれる）、関数は `verify_jwt = false` にして `SUPABASE_SECRET_KEYS` と照合する（`_shared/service_auth.ts`）
- **教訓**: サーバー間呼び出しの認証は**本番で実際に一度呼んで確かめるまで**動くと思わない。副作用のない `dry_run` を関数に持たせておくと、cron 有効化前に本番で安全に通しテストできる（今回それで有効化前に発見できた）

## セッション前日リマインダー（フェーズ8.3②、2026-09-12）で得た知見

### JST の「暦日」判定は範囲比較で書く（索引と正しさの両方のため）

- `(session_date AT TIME ZONE 'Asia/Tokyo')::date = target_date` は正しいが `idx_sessions_session_date` が効かない。`session_date >= target_date::timestamp AT TIME ZONE 'Asia/Tokyo' AND session_date < (target_date + 1)::timestamp AT TIME ZONE 'Asia/Tokyo'` の範囲比較にする（EXPLAIN で Bitmap Index Scan を確認）
- `CURRENT_DATE` や Edge 側の `toISOString().split('T')[0]` は UTC 日付なので、JST 0:00〜8:59 のセッションを「前日」に誤分類する。**UTC 日付で判定すると壊れる時刻（JST 0:30 = UTC 前日 15:30）を SQL テストの境界ケースに必ず入れる**。誤実装に差し替えてテストが落ちること（判別力）まで確認した
- 関連: `supabase/migrations/20260913000000_session_reminder.sql` / `supabase/tests/session_reminder_test.sql`

### 通知の dedup_key には「いつの通知か」を含める

- `notification_logs.dedup_key` は UNIQUE で、設定 OFF や quiet hours で skip した場合も行が残るため**同一キーの再送は永久に不可**。セッション ID だけをキーにすると別日へリスケされても再送されない
- `session_reminder:<session_id>:<対象日>` のように対象日を含め、「別日へのリスケは再送・同日内の時刻変更は再送しない」を仕様として明文化した

### push を伴う cron 起動 Function は dry_run 省略時に送らない

- 既存は `auto-skip-workouts`（省略時=実行）と `cleanup-ai-images`（省略時=dry run）で既定が不統一だった。実顧客に通知が飛ぶ関数は**省略時 dry run**にし、cron の body で `{"dry_run": false}` を明示する。手動実行・検証時の事故を防げる

### 通知種別の追加は4箇所を同時に

- `push.ts` の kind ユニオン / `notification_preferences.kind` の CHECK 制約 / Mobile の `NotificationKind` enum（+State・switch）/ Web の種別一覧（トレーナー宛なら）。**CHECK 拡張 migration を先にリモート適用しないと、Mobile のトグル保存が check_violation で失敗する**

## SECURITY DEFINER 関数の権限是正（フェーズ5.6、2026-09-13）で得た知見

### 関数の EXECUTE は「anon から剥がす」だけでは閉じない
- PostgreSQL は関数作成時に **PUBLIC へ EXECUTE を既定で付ける**。加えて Supabase のプラットフォーム既定（postgres が public に作る関数への default privileges）で anon / authenticated / service_role にも付く（20251230131753 はそれを記録しただけで、fresh DB では同じ `ALTER DEFAULT PRIVILEGES` で再現される）。anon は PUBLIC のメンバーなので、`REVOKE ... FROM anon` だけでは PUBLIC 経由で実行できてしまう。**SECURITY DEFINER 関数を作ったら `REVOKE ALL ... FROM PUBLIC` と `FROM anon` を必ずセットで書く**
- `CREATE OR REPLACE FUNCTION` は既存の ACL を保持する。REVOKE を書かない限り、関数を作り直しても権限は1ミリも変わらない
- テストでは `has_function_privilege('anon', ...)` に加えて **`proacl IS NOT NULL`（NULL = 既定権限 = PUBLIC に EXECUTE）と `aclexplode(proacl)` の `grantee = 0`（PUBLIC）** を検査する
- 関連: `supabase/migrations/20260913000500_capture_remote_definer_functions.sql` / `supabase/migrations/20260913000510_harden_definer_functions.sql` / `supabase/tests/definer_functions_privileges_test.sql`

### 是正の前にリモートの実定義を取る（repo の定義は古いことがある）
- `calculate_achievement_rate` は repo（20251230131753）より新しい本体（開始体重 NULL 時に最古の体重記録へフォールバック）が**リモートにだけ**あった。`mark_messages_as_read` はリモートにしか存在しなかった（2026-02-08 に migration を経ずに作成）
- repo の定義を土台に `CREATE OR REPLACE` すると、権限の是正と同時に**本番ロジックを巻き戻す**。先に「一言一句の追認 migration（リモート no-op）」→「是正 migration」の2本に分けた。追認の一致は `prosrc` の md5 で確認する（行末空白も含めて一致させる。エディタの自動トリムに注意）
- dump から owner の push までの間にリモートが変わると、追認・是正の `CREATE OR REPLACE` がそれを黙って巻き戻す。**両 migration の先頭に `md5(prosrc)` のドリフトガード**を置き、想定外の本体なら `REMOTE_DRIFT_SINCE_CAPTURE` で push ごと中断させる（fresh DB 用に repo の旧本体の md5 も許容値に入れる）
- MCP（execute_sql）が無いセッションでも、`supabase db dump --linked --schema public`（読み取り専用トランザクションの pg_dump）でリモートの関数定義と GRANT は取れる。`supabase migration list --linked` でリモートの適用履歴も見られる。ただし **cron.job の中身は dump に出ない**（CLI の一時ログインロールでは cron スキーマのデータが取れない）

### `SET search_path = ''` は関数内で発火するトリガーにも効く
- 関数の SET 句は実行中ずっと有効なので、関数の DML が発火させるトリガー関数（search_path 未設定のもの）も空の search_path で動く。**是正前に、DML 先テーブルのトリガー関数本文が無修飾参照を含まないか確認する**（今回は `update_updated_at_column()` が `NOW()` のみで安全、`on_message_update` は `UPDATE OF content` なので read_at 更新では発火しない）

### DEFINER 関数の本文チェックで「auth.uid() が NULL なら許可」にしない
- service_role キーの JWT は sub を持たないため、Edge Function を通すために「uid NULL は許可」と書きがちだが、それだと **sub の無い authenticated クレーム**も通る。許可するのは `auth.jwt() ->> 'role' = 'service_role'` と、`auth.jwt() IS NULL`（JWT クレーム自体が無い直接 DB 接続 = postgres / cron）だけにした。比較は `IS DISTINCT FROM` で NULL を拒否側に倒す（`p_client_id` が NULL のときの素通り防止も同じ）
- 実際の anon キー / publishable キーの要求は `{"role":"anon"}`（sub 無し）を持つので本文チェックでも拒否されるが、本文はあくまで第2層。**クレーム無しの anon セッションや、本人のクレームを持った anon は本文上「直接 DB 接続」「本人」として通ってしまう**ため、テストは (a) クレーム無し anon と (b) クレーム付き anon で GRANT 層を単独で検証する（上の RLS テストの教訓の関数版）。拒否の種類は `SQLERRM`（本文 = `ACHIEVEMENT_RATE_FORBIDDEN` / GRANT 層 = `permission denied for function ...`）まで見分ける。負の対照6本（anon へ GRANT / 本文チェック除去 / PUBLIC へ GRANT / search_path=public / authenticated へ GRANT / service_role へ GRANT）で、それぞれ狙ったケースだけが FAIL することを確認した
- PostgREST 経由では 42501 は anon（公開キー・publishable キー）→ **401**、authenticated / service_role → **403** になる

### cron ジョブの実行ロールを EXECUTE 剥奪で壊さないためのガード
- `cron.job` には RLS（`username = CURRENT_USER`）があり、postgres が全ジョブを見られるのは BYPASSRLS を持つからにすぎない。migration 内のガードは「ジョブが見えない」を黙って skip せず WARNING にし、実行ロールが EXECUTE を失う場合は例外で migration 全体を中断させる
- postgres では `cron.job.username` を変更できない（superuser 必要）。ガードの負の対照は「オーナーから EXECUTE を剥がす」で代替した

### 共有ローカルスタックを使えないときは隔離スタックで検証する
- 他セッションが共有 DB（`supabase_db_fit-connect`）で migration 検証中だったため、scratch の git worktree で `config.toml` の `project_id` とポート（5532x）だけを変え、studio / inbucket / realtime / edge_runtime を無効化した隔離スタックを `supabase start` → 検証 → `supabase stop --no-backup` した。repo の config.toml は触らない
- `supabase start` が CPU ほぼ 0 のまま進まない場合、既定版の PostgREST イメージの pull で止まっていることがある。`supabase/.temp/rest-version` に**リモートと同じ版（v12.2.3、ローカルにキャッシュ済み）**を置くと pull 不要になり、API 検証も本番と同じ PostgREST で行える
- **migration のタイムスタンプはリモート適用履歴と一緒に動く標的**。当初は「リモート適用済みの 000300」と「保留中の 000400」の間（000310 / 000320）に置いたが、作業中にオーナーが 000400 をリモートへ適用し、そのままでは `--include-all` が必要になった（`db push --dry-run` が「Remote migration versions not found」で検出）→ 000500 / 000510 に振り直した。**引き渡し直前に `supabase migration list --linked` と `db push --dry-run` を取り直し、リモートの最新より後ろに並んでいることを確認する**。並行ブランチ（feature/client-alerts の 20260914*）が先に入った場合も同じ確認が要る

## cron 本番初回実行と sessions.memo の露出（2026-09-13）で得た知見

### cron の「succeeded」は HTTP の成否ではない — 初回実行の後は関数ログで status を見る

- **症状**: `cleanup-ai-images` の初回（2026-09-13 04:00 JST）は `cron.job_run_details` では succeeded だったが、実際は Edge Function 内の `rpc('find_orphan_ai_images')` が PostgREST から 504 Gateway Timeout（約7秒待ち）を受けて 500 終了し、削除候補5件が残っていた。SQL 自体は 6.5ms、PostgREST 側にログなし＝一時障害
- **原因**: pg_net の `net.http_post` はリクエストを積んだ時点で戻るので、cron の成否は「投げたか」だけ。結果は `net._http_response`（保持は既定6時間）と Edge Function ログ（`function_edge_logs` / `function_logs`）にしか残らない。さらに auto-skip / cleanup の cron は pg_net 既定の5秒タイムアウトのままで、遅い応答は `timed_out` になり中身を確認できなかった（→ 2026-11-01 訂正: pg_net 0.14.0 はタイムアウトでも `timed_out` を埋めず、`error_msg` に出る。このファイルの「pg_net 0.14.0 の応答の形」）
- **対策**: 3つの cron 関数の DB / Storage 呼び出しに、一時障害（status 0・5xx・例外）に限った再試行を入れ、cron の HTTP タイムアウトを60秒に揃えた（push 送信は二重送信を避けるため再試行しない）
- **教訓**: cron を有効化したら、**初回実行の後に Edge Function ログで status を確認する**。副作用の結果（skipped 件数・残った候補数）を SQL で数えるのが一番確実（auto-skip はこれで9件 skipped を確認できた）
- **その後（同日 20:00 JST）**: send-session-reminders の初回本送信でも、対象抽出の RPC が1回目に 504 を受けたが、再試行で成功した（ログに `[retry] ... attempt 1/3 failed (status=504 ...)`）。04:00 と 20:00 のどちらも毎時0分ちょうどの呼び出しで起きている

### 「トークンが登録できた」は「通知が届く」ではない — FCM→APNs は実送信で確かめる

- 2026-08-29 の APNs 対応では、実機の FCM トークンが `device_tokens` に保存されることまでを確認して完了扱いにしていた。9/13 のリマインダー初回送信で、FCM が `401 Invalid APNs credential`（THIRD_PARTY_AUTH_ERROR）を返し、**本番の push は一度も届いていなかった**ことが分かった（notification_logs に sent が0件）
- 原因は Firebase Console 側の APNs 認証キー（.p8）の未登録または不正。コードでは直せない
- **教訓**: 通知の検証は「トークン保存」ではなく「実機に届く + notification_logs が sent」まで行う。notification_logs の status 別件数（sent が0のままか）を定期的に見るだけで、配信経路の断絶に気づける

### 行単位 RLS は全列を見せる — 他ロールに SELECT を開けたテーブルの内輪の列は漏れる

- フェーズ8.3①で `sessions` に顧客用 SELECT ポリシーを足した結果、アプリが取得・表示していなくても、顧客は API 経由でトレーナーの内輪メモ `memo` を読める状態だった（本番の記入が0件のうちに発見）
- RLS が決めるのは行の可否だけで、列は GRANT 単位。トレーナーと顧客はどちらも `authenticated` なので、列の GRANT でも分けられない
- **対策**: 顧客用ポリシーを DROP し、返す列を許可リストで固定した SECURITY DEFINER 関数 `get_my_sessions` 経由に切り替えた。SECURITY DEFINER ビューは、自動更新可能ビュー経由で書き込みが RLS をすり抜ける危険と、Supabase Advisor の `security_definer_view` エラーがあるため採らなかった
- **教訓**: 他ロールに SELECT を開けるポリシーを足すときは、行ではなく**「このテーブルの全列を相手に見せてよいか」**で判断する。内輪の列があるなら、列を絞った関数経由にするか別テーブルに分ける

## 異常検知エンジン（フェーズ9 PR1、2026-09-13）で得た知見

### 行単位 RLS の WITH CHECK は他の列を守らない — 利用者が書ける値は「敵対的な入力」として扱う

- `clients_update_own` は `client_id = auth.uid()` しか見ないので、顧客は自分の行の `created_at` や `trainer_id` まで書き換えられる。messages の INSERT / UPDATE も `sender_id` / `receiver_id` しか見ず、`read_at`・`created_at`・`receiver_type` を自由に書ける（リモートの pg_policies で確認。修正は別タスク）
- レビューで実害が2つ見つかった: (1) 顧客が `created_at = '-infinity'` にするだけで、全トレーナー分の検知バッチが日付計算の 22008 で毎日落ちる (2) 担当関係の無い誰かが既読（read_at）を偽造して、他人の顧客の「最終到着日」を動かし、アラートを出したり消したりできる
- **対策**: 検知側で `isfinite()` の絞り込みと、snapshot から消えた顧客の行を ineligible で閉じる処理を入れた。既読は「今の担当トレーナーが送った分」だけを数える
- **教訓**: SECURITY DEFINER の一括処理は、**利用者が書ける列の値が1件でも想定外だと全員分が止まる**。DEFINER から読む列は「誰が書けるか」を pg_policies で確かめ、書けるなら値の範囲と出どころ（送信者など）で絞る

### 条件の違う複数の UPDATE で状態遷移するなら、先に FOR UPDATE で対象行をロックする

- 検知の本実行は、継続中のアラートを「再浮上」「open のまま昇格」「値だけ更新」の3本の条件付き UPDATE で更新する。その間にトレーナーの「対応済み」（API の条件付き UPDATE）が挟まると、昇格したときの再浮上が失われる
- 遷移の前に `SELECT ... FROM alerts WHERE resolved_at IS NULL FOR UPDATE` を取り、API の UPDATE を本実行のコミットまで待たせた

### SQL を直接呼ぶ cron と HTTP 経由の cron では、失敗の見え方が違う

- `detect-client-alerts` は pg_cron から SQL 関数を直接呼ぶので、例外は `cron.job_run_details` に failed で残る（HTTP 経由の cron は投げた時点で succeeded になる。8.4 の教訓）。push しない処理に Edge Function を挟む理由は無い

### 睡眠の upsert と `set_updated_at` トリガーへの依存

- 「アプリからデータが届いた日」は、Mobile の睡眠 upsert が同期のたびに約30行の `updated_at` を更新することにも頼っている。weight / sleep を一括 UPDATE する migration を流すと全員が「今日同期した」ように見え、休眠中の顧客が監視対象に戻って「記録なし」が大量に出る。流すときはトリガーを一時的に無効にするか、前後で検知を止める
- 兼務アカウント（トレーナーでもあり、別トレーナーの顧客でもある）の痕跡は、`sender_type` / `receiver_type` で分けないと混ざる


## parse-message-tags の本番 URL 直書きと未認証（フェーズ5.7、2026-09-22）で得た知見

### DB トリガーに本番の URL を直書きすると、migration を流したすべての DB が本番を呼ぶ

- **症状**: 本番の `notification_logs` に、Seed.sql のプレースホルダー顧客（`11111111-…` / `22222222-…`）宛ての `kind='message'`・`status='skipped'` が 18 行あった（その後の照会で実数は 186 行。2026-07-26 の notification_logs 新設直後から、seed 投入のたびに書かれていた）。ローカル・隔離スタックの `supabase start` / `db reset`（Seed.sql のメッセージ投入）が原因
- **原因**: `call_parse_message_tags()` が `https://<本番 ref>.supabase.co/functions/v1/parse-message-tags` を直書きしていた。コミットされたメッセージの INSERT / content UPDATE は、どの DB で起きても本番の関数へ送られる。本番の関数は payload を信用して動くので、たまたまプレースホルダー UUID が本番に無かったから記録と push が作られなかっただけ（ロールバックしたトランザクションは pg_net のキュー行ごと消えるので送られない）
- **対策**: 送信先は環境ごとの Vault（`project_url`）から組み立て、**無ければ送らない**（WARNING だけ）。フォールバック URL は持たない。`net.http_post` は url が NULL だと `net.http_request_queue` の NOT NULL 違反でメッセージの INSERT 自体を落とすので、skip 分岐は「親切」ではなく必須
- **教訓**: トリガー・cron から外部 HTTP を呼ぶ SQL に**環境固有の値を直書きしない**。「その migration を空の DB に流したら、どこへ何が飛ぶか」をレビュー観点に入れる。検証は「Vault 空で Seed.sql をコミットしても pg_net の要求 0 件・応答 0 件」で確かめた

### Vault を読むトリガーは、トリガー関数そのものを SECURITY DEFINER にする

- トリガー関数は INSERT したロール（authenticated）の権限で動くので、Vault を読むには DEFINER が要る。「secret を返す DEFINER ヘルパー」や「payload を受けて送る DEFINER ヘルパー」に分けると、INVOKER のトリガーから呼ぶために authenticated へ EXECUTE を付けざるを得ず、PostgREST RPC から secret の取得・任意 payload の送信ができてしまう
- トリガー関数はトリガー以外から呼べない（`trigger functions can only be called as triggers`）うえ、**発火時に EXECUTE は検査されない**（検査は CREATE TRIGGER の時だけ）。なのでトリガー関数を DEFINER にして EXECUTE を全ロールから剥がすのが最小権限になる。テストで「authenticated に EXECUTE が無いのにトリガーが発火する」ことまで確かめた

### Webhook 型の Edge Function は payload を「通知」と割り切り、DB から取り直す。ただし DB の値も「誰が書けるか」次第

- 認証（`_shared/service_auth.ts` で apikey を照合）を入れても、payload の sender_id / content / created_at を使い続けると「secret を持つ呼び出し元が間違った値を送る」事故に弱い。type と record.id だけを使い、行を service role で取り直す（jsonb カラムが payload に入らない罠の対策とも一致）
- DB の sender_id が信用できるのは、それを**書ける経路が絞られている間だけ**。INSERT は `WITH CHECK sender_id = auth.uid()` で固定されるが、受信者用の UPDATE ポリシーは列を制限しておらず、受信者が sender_id / content を書き換えて on_message_update を起こせる（`fix/rls-column-write-guards` で塞ぐ前提）。記録の作成・削除は `sender_type = 'client'` のときだけにし、トレーナー発のメッセージは通知だけにした

### ローカルで secret キー認証の Edge Function を通す方法（CLI v2.75）

- ローカルの CLI は edge runtime に `SUPABASE_SECRET_KEYS` / `SUPABASE_SECRET_KEY` を渡さない（`SUPABASE_` で始まる env は functions の env ファイルからも弾かれる）。代わりにローカルの kong が `apikey: <ローカルの sb_secret>`（Authorization なし）を `Authorization: Bearer <ローカルの service_role JWT>` に書き換えるので、`service_auth.ts` の互換経路で通る
- DB コンテナから見たローカル API は `http://kong:8000`（スタックの Docker ネットワーク内のエイリアス。project_id / ポートによらず同じ）。ローカルの Vault に `project_url = http://kong:8000` と `secret_key = supabase status の Secret` を入れれば、トリガー → pg_net → 関数 → DB を通しで検証できる（手順: `2026-07-10-cron-vault-setup.md` §1-3）

### 並行ブランチと migration のタイムスタンプが衝突する

- 同じ日に別セッションの worktree（`fix/rls-column-write-guards`）が**未コミットの** `20260922000000_*.sql` を作っていた。同じ version だと後から push する側が schema_migrations の主キーで衝突する。作成前に `git worktree list` の各 worktree の `supabase/migrations/` も覗き、空いている番号（今回は 000100）を使う。どちらが先に push されても、後の側は引き渡し直前に `migration list --linked` と `db push --dry-run` で並びを確認する（5.6 の教訓と同じ）

### 隔離スタックは修正が develop に入るまで seed を無効にする

- 修正前の migration で起動した隔離スタックは、`supabase start` / `db reset` の seed 投入だけで本番を叩く。隔離スタックの scratch の config.toml に `[db.seed] enabled = false` を入れ、reset は `--no-seed` で行った。検証時点で他セッションの隔離スタック（`fit-connect-triage` / `fit-connect-colguard`）も起動していたので、18 行より増えている可能性がある（削除文は user_id で絞るので件数によらず有効）
- 負の対照: 隔離スタックの edge runtime に旧 index.ts を戻し、認証なしで偽 payload を POST すると 200 で `recorded_at = 2000-01-01` の体重記録が作られた。新しい関数では同じ POST が 401

## 顧客詳細の体重表示の取り違えとアバターの壊れた画像（フェーズ8.5、2026-09-22）で得た知見

### 取得関数の並び順を呼び出し側で「暗黙に」前提にしない — 似た関数のロジックを流用すると逆順のまま動く

- **症状**: 顧客詳細の体重タブ「最近の記録（最新5件）」に最新の記録が出ず、最古の5件が古い順に並んでいた（8/7 に +0.3）。同じページの KPI「現在体重」は最古の体重、「月間変動」は常に 0、体重予測（BMR・1ヶ月後予測）も最古の体重で計算されていた。半年間誰も気づかなかった
- **原因**: `getWeightRecords` は作成時から古い順。UI 刷新（0c16d3f）で、新しい順を返す `getClientListMetrics` 用のロジック（`records[0]` が最新・`find(<=30日前)`）を、古い順のデータにそのまま流用した。取得関数は正しく、壊れたのは呼び出し側の前提
- **対策**: 表示用の値（最新・最新 N 件・前回比・N 日前比）は**並び順に依存しない純粋関数**（`src/lib/weight/weightRecordSelectors.ts`）で算出し、テストは古い順・新しい順・シャッフルの3通りの入力で同じ結果になることを確かめる。取得関数の順序を変えて直す案は、`WeightChart` が props の配列をその場で sort していた（描画中に親の state を書き換える）ため、ALL 期間を押すと再発する不安定なバグになるので採らなかった
- **教訓**: `[0]` / `slice(0, N)` / `[i + 1]` を「最新」「前回」の意味で書くときは、**その配列を作った関数の order を必ず読む**。新しい順・古い順の取得関数が混在するコードベースでは、呼び出し側に並び順の前提を持たせない。`.sort()` は入力配列を破壊するので props / state には使わない（`[...xs].sort()`）

### 外部 URL の画像は読み込みに失敗しうる前提で、失敗時の表示を用意する

- Google のプロフィール写真（lh3.googleusercontent.com）を hotlink しているアバターが、ユーザーのブラウザでだけ壊れた画像アイコンになった。URL 自体は curl でも別ブラウザでも 200 で読める。外部ホストは 403 / 429・拡張機能のブロック・写真の差し替えによる失効などで**こちらの制御外で失敗する**
- `ProfileAvatar` と `ClientCard` の next/image に onError が無かったので、失敗すると alt テキスト付きの壊れた画像のまま残った（`StorageImg` は fallback 済みだった）。失敗した URL を state に持ち、同じ URL の間はイニシャル表示、URL が変われば再試行する形にした。Referer は送らない（`referrerPolicy="no-referrer"`）
- 失敗の原因をユーザーの環境で確かめるには DevTools の Network のステータス（403 / 429 / `(blocked:other)` / `ERR_BLOCKED_BY_CLIENT`）を見てもらう。こちらのブラウザで再現しないからといって「直った」とは言わない
- ログに URL 全体を出さない（Supabase の署名 URL はクエリにトークンを含む）。ホスト名だけ出す

### timestamptz を素の日付（'yyyy-MM-dd'）で `.lte` すると終了日がほぼ丸ごと漏れる

- レポート概要が `.lte('recorded_at', endDate)` で絞っており、`'2026-09-22'` は 2026-09-22 00:00 UTC（JST 9:00）として比較されるため、終了日の JST 9:00 以降の記録（今日の体重）が出なかった。上限は `.lt('recorded_at', 翌日)` の半開区間にする（`src/lib/report/recordedAtRange.ts`。翌日の計算は UTC で行い、実行環境のタイムゾーンに左右されないようにする）
- 同じ期間を「UTC の日付文字列で比べるビュー」と「timestamptz を素の日付で比べるビュー」で扱うと、同じ画面の中で数値が食い違う。期間フィルタと日付の数え方（UTC / ローカル）は 1 画面の中で揃える（ヒートマップはまだローカル日付で数えている。フォローアップ）

## 列単位の書き込みガード（フェーズ5.8、2026-09-22）で得た知見

### 行単位の WITH CHECK は他の列を守らない

- **症状（2026-09-13 リモートの pg_policies 照会で確認）**: `clients_update_own` は `WITH CHECK (client_id = auth.uid())` だけなので、顧客は自分の行の `trainer_id`（任意のトレーナーへの紐づけ・担当外し）/ `created_at`（`'-infinity'` 等。フェーズ9 は登録日として使う）/ トレーナーが決める列（目標体重・目的など）を書き換えられた。messages も INSERT は `sender_id` だけ、送信者の UPDATE は `sender_id` だけ（`created_at` を未来にすれば5分の編集枠も延ばせる）、受信者の UPDATE は `receiver_id` だけを縛っていて、受信者が本文・タグ・メタデータまで書き換えられた
- **原因**: RLS が決めるのは「どの行か」だけ。WITH CHECK は新しい行が条件を満たすかを見るだけで、**条件に出てこない列は何に変えても通る**。上の「行単位 RLS は全列を見せる」（読み取り側）の書き込み版。フェーズ9 の「行単位 RLS の WITH CHECK は他の列を守らない — 利用者が書ける値は敵対的な入力」（上）は**読む側（検知バッチ）での防御**で、本節は**書く側での封鎖**。両方が要る（封鎖前に書かれた値・service_role が書く値は検知側で引き続き疑う）
- **対策の選び方**:
  - 書き手のロールが違う（顧客 = authenticated / トレーナー = supabaseAdmin の service_role）→ **列レベル GRANT**（trainers の 20260712000000 §4 と同じ方式）。clients はこれ
  - 書き手が同じロール（送信者も受信者も authenticated）→ 列 GRANT では区別できないので **BEFORE トリガー**。messages はこれ。UPDATE は `to_jsonb(NEW) - 許可列` と `to_jsonb(OLD) - 許可列` の比較にすると、今後追加される列も既定で保護される
  - システム列（created_at / read_at / edited_at）は拒否ではなく**強制値で上書き**すると、端末時計の値を送っている既存アプリ（Mobile の edited_at は offset 無しのローカル時刻で 9 時間ずれていた、Web の read_at はブラウザ時計）を壊さずにサーバー時刻へ揃えられる
- **ポリシーを足すときのチェック**: 「その行の**どの列を、誰が、どんな値に**書いてよいか」を列ごとに表にしてから書く。正規の書き込み経路（Mobile / Web / Edge Function / DEFINER 関数）を全数調査して表の根拠にする
- 関連: `supabase/migrations/20260922000200_column_write_guards.sql` / `supabase/tests/column_write_guards_test.sql`

### PostgREST の upsert は SET 句の全列に UPDATE 権限が要る（衝突しない初回でも）

- Mobile の登録は `upsert(..., onConflict: 'client_id')` = `INSERT ... ON CONFLICT (client_id) DO UPDATE SET <ペイロードの全列> = EXCLUDED.<列>`。PostgreSQL は **SET 句の列の UPDATE 権限を計画時に検査する**ため、`trainer_id` の UPDATE 権限を剥がすと、行がまだ無い初回登録まで permission denied で落ちる
- そこで `client_id` / `trainer_id` にも UPDATE 列権限を残し、トリガーで「OLD と同じ値の再送だけ許可」にした（登録リトライは同じ trainer_id を送るので通る）
- **列 GRANT の変更は、実アプリと同じ HTTP リクエストで検証する**。SQL テストだけでは PostgREST が組み立てる SQL の形（upsert の SET 句、`.select()` の RETURNING）を再現しきれない。今回は postgrest-dart のソースを読んで同じクエリ文字列・`Prefer` ヘッダーを raw fetch で再現し、隔離スタックの PostgREST に投げた（47 ケース）

### トリガーで「誰が書いているか」は current_user で見る（auth.role() ではない）

- PostgREST は `SET ROLE authenticated / anon / service_role` するので、SECURITY INVOKER のトリガー関数内の `current_user` は呼び出し元ロールになる。**SECURITY DEFINER 関数の中から発火した場合は所有者（postgres）**になるので、`IF current_user NOT IN ('authenticated', 'anon') THEN RETURN NEW` で service_role と DEFINER 関数（`mark_messages_as_read`）を素通しできる。`auth.role()` は JWT のクレームを読むだけなので DEFINER 関数内でも 'authenticated' のままで、使うと DEFINER 経路まで制限してしまう
- ガード関数自身は SECURITY INVOKER（DEFINER にすると current_user が失われる）+ `SET search_path = ''` + 完全修飾。トリガー関数は発火時に EXECUTE 権限を要らないので、EXECUTE は PUBLIC / anon / authenticated から剥がしてよい（テストで確認済み）
- **BEFORE ROW トリガーは RLS の WITH CHECK より先に走る**。固定コード（`MESSAGES_SENDER_MISMATCH` 等）で先に落とせる一方、トリガー内の参照クエリは呼び出し元の RLS の下で動くので、正規の呼び出し元から見える行だけで判定を組む（見えなければ拒否 = fail closed）
- BEFORE トリガーは名前順に発火する。`messages_guard_update` は `set_updated_at` より先に走るので、updated_at は比較対象から外した
- anon は GRANT 剥奪で先に permission denied になるが、将来の `GRANT ALL`（Supabase の既定権限）で戻っても書けないように、トリガーでも `ANON_WRITE_FORBIDDEN` で拒否する。負の対照で anon に GRANT を戻すと、messages の書き込みはこの層で止まり、clients の UPDATE は `clients_update_own` が `TO authenticated` のため RLS で 0 行になる

### REVOKE は「自分が付与した権限」しか剥がさない — 権限の最終形は migration の末尾で検査する

- `REVOKE ... FROM authenticated` を postgres が実行しても、**別の grantor（例: GRANT OPTION を持つ service_role）が付けた権限は WARNING も無く残る**（隔離スタックで再現済み）。オーナーが手で push するリモートでこれが起きると、列 GRANT に切り替えたつもりでトレーナー所有列が書けたままになる
- 対策: migration の最後に `has_table_privilege` / `has_column_privilege` / `has_any_column_privilege` とトリガーの存在・有効状態を検査する DO ブロックを置き、想定と違えば例外で migration ごと中断させる（`COLUMN_GUARD_PRIVILEGE_CHECK_FAILED`）

### ポリシーの OR 結合で「別の役割の USING」から行に入られる — 自分宛ての行に注意

- 受信者の UPDATE ポリシーには時間制限が無い。`sender_id = receiver_id`（自分宛て）の行では、送信者として5分を過ぎても受信者ポリシー経由で行に入れ、ガードが「送信者だから content 可」と判定していた（レビューで発見）
- **トリガーで役割ごとの許可列を決めるときは、その役割の RLS 条件（ここでは5分の編集枠）もトリガー側で同じ式で再確認する**。PERMISSIVE ポリシーは OR なので、どのポリシーで行に入ったかをトリガーは知らない

### ローカルスタックで messages を INSERT すると本番の Edge Function が呼ばれていた（→ 5.7 で是正済み）

- 本タスクの検証中、隔離スタックを seed 付きで起動しただけで本番の `notification_logs` に行が入り、`call_parse_message_tags()` の本番 URL 直書きが見つかった（5.7 / #89 で是正。経緯と教訓は上の「DB トリガーに本番の URL を直書きすると、migration を流したすべての DB が本番を呼ぶ」「隔離スタックは修正が develop に入るまで seed を無効にする」）
- 是正前の回避策として使ったのは、SQL テストは BEGIN…ROLLBACK（pg_net のキュー行も巻き戻る）、reset は `--no-seed`、メッセージを実際に書く API テスト・UI QA の前に隔離 DB の中だけで呼び出し先 URL を到達不能なアドレスへ差し替える、の3つ

### DB だけの変更でも UI QA は「migration を当てた隔離スタック」に向けたアプリで行う

- アプリのコードが変わらない変更（RLS・GRANT・トリガー）は、本番や共有スタックを向いたアプリで QA しても何も検証できない（しかもテストデータが本番に入る）。アプリを**隔離スタックへ向けて**正規経路を実際に通す
- Web: worktree には `.env.local` が無いので、`NEXT_PUBLIC_SUPABASE_URL` / `NEXT_PUBLIC_SUPABASE_ANON_KEY` / `SUPABASE_SERVICE_ROLE_KEY` を隔離スタックのローカル既定キーで環境変数として渡して `pnpm dev --port <別ポート>`（3000 は他セッションが使っていることがある）。ログインはパスワード入力をせず、テスト用トレーナーのセッションを `sb-127-auth-token`（`base64-` + base64url(JSON)）Cookie として内蔵ブラウザに入れた
- Mobile: worktree の `assets/.env`（本物のコピー）を隔離スタックの値で書いた別ファイルに一時的に差し替え（元ファイルは読まない。終わったら `cp` で戻す）、`flutter build ios --simulator --debug`。他セッションが起動中のシミュレータは避けて別機種を boot。ログインは隔離スタックの Mailpit（`/api/v1/messages`）からマジックリンク（PKCE）を取り、`open_url` でシミュレータに開かせる
- 同意ダイアログ等のテスト用前提データは、隔離 DB に直接入れてよい（今回は user_consents）

### チェック済みのタスクでも実装を確かめる

- IMPLEMENTATION_TASKS 5.1 では cat7 1-B「anon への書き込み系 GRANT の REVOKE」が `[x]` だったが、どの migration にも REVOKE は無く、リモートでも clients / messages は anon に `arwdDxt` のままだった。**権限系のチェック項目は `relacl` / `has_table_privilege` で実物を見る**。今回剥奪したのは anon の clients INSERT / UPDATE と messages INSERT / UPDATE / DELETE だけ（clients の DELETE、両テーブルの TRUNCATE、他テーブルは未実施）

## デイリートリアージ（フェーズ9.2 PR2、2026-09-22）で得た知見

### RLS 付きの表を読む SQL 関数で `(SELECT auth.uid())` と書くと、索引が効かない計画になることがある

- 未返信 RPC（SECURITY INVOKER）の最初の版は、顧客ごとにトレーナーの受信箱全体を走査する計画になり、合成データで 155ms かかった。原因は2つ: (1) 関数本体の `(SELECT auth.uid())` は計画時に値が分からず、索引条件として使われなかった (2) 「返信が無いときは -infinity」の coalesce を比較の側に書くと、RLS 下で索引条件にならなかった
- `auth.uid()` を直接書き、coalesce を「最後の返信」を求めるサブクエリの中に移すと、`(sender_id, created_at DESC)` / `(receiver_id, created_at DESC)` の範囲走査と逆順 LIMIT 1 になり 1.3ms（結果の差分 0 行）
- **教訓**: RLS ポリシーでは `(SELECT auth.uid())` で包むのが定石だが、関数本体のクエリでは逆効果になることがある。SQL 関数を書いたら、**本番と同じロール・JWT クレーム**で合成データを入れて EXPLAIN を取り、索引が使われているかを確かめる（postgres では auto_explain を LOAD できないので、本体クエリを取り出して EXPLAIN する）


## 顧客編集 API の IDOR（フェーズ5.9、2026-09-22）で得た知見

### 所有検証の後に request body をスプレッドすると、検証した id が body で上書きされる

- **症状**: `PUT /api/clients/[client_id]` がパスの id で `trainerOwnsClient` を通したのに、`updateClient({ clientId: client_id, ...body })` の `...body` が後ろにあるため、body の `clientId` が勝つ。helper は supabaseAdmin（RLS バイパス）なので、自分の顧客のパス経由で他トレーナーの顧客を更新できた
- **原因**: 5.5 のガード横展開は「各ルートに所有検証があるか」を確認したが、「検証した値と、実際に DB の WHERE に渡る値が同じか」は見ていなかった。helper 側の列の許可リストは「どの列を書くか」しか守らず、「どの行を書くか」を決める id は守らない。DB 側の列ガード（5.8）も service_role は対象外なので、supabaseAdmin を使う API Route の穴は API Route で塞ぐしかない
- **対策**: body はスプレッドせず、許可リストのフィールドだけを分割代入して helper に渡す（`clientId` を最後に置くだけだと、他の未知のキーは素通りのまま）。検証済みの id は params / `auth.user.id` からだけ取る
- **テスト**: helper（updateClient）をモックすると「ルートが何を渡したか」しか見えない。supabaseAdmin のクエリビルダを記録するモックにして、**最終的に DB に渡る `eq(...)` の値と UPDATE のペイロード**を検証する（`src/app/api/clients/clients-update.test.ts`、流儀は `alerts-auth.test.ts`）。修正前のコードで落ちることを確認してから直す
- **横展開のチェック方法**: `grep -rnE "\.\.\.(body|rest|payload|params)" src/app/api` に加え、body を読む全ハンドラで「所有検証に使った変数」と「`.eq(...)` / insert の id に使った変数」が同じかを目で追う

## 残りの関数の search_path 固定とトリガー関数の権限（フェーズ5.10、2026-09-22〜23）で得た知見

### 本体が修飾済みなら `ALTER FUNCTION ... SET search_path` で固定する（CREATE OR REPLACE しない）
- `ALTER FUNCTION f() SET search_path = ''` は proconfig だけを変え、本体（prosrc）・owner・ACL・COMMENT・揮発性・SECURITY 属性を残す。本体を書き換えないので「リモートの実定義を追認してから是正」の 2 段構えが要らず、migration の差分も「変えたこと」だけになる
- ただし ALTER はエラーにならないため、本体に無修飾の参照が残っていると**利用者の操作で初めて壊れる**（顧客登録のトリガー、メッセージ Webhook など）。本体が「空の search_path で動く」とレビューした時点のものであることを md5(prosrc) のガードで確かめてから ALTER する
- MCP が無くても、`supabase db dump --linked --schema public` の関数定義を scratch スキーマに読み込めば、リモートの md5(prosrc) をローカル DB で計算できる。手順の正しさは、値の分かっている関数（5.6 の 2 本）を対照にして確かめた

### トリガー関数の EXECUTE は発火時に検査されない — 剥がしてよく、直接呼び出しで GRANT 層をテストできる
- PostgreSQL がトリガー関数の EXECUTE を見るのは CREATE TRIGGER の時だけ。authenticated / service_role から EXECUTE を剥がしても、その役割の INSERT / UPDATE でトリガーは発火し続ける（SECURITY DEFINER のトリガーも同じ）。migration は postgres（オーナー）で流れるので、既存関数を使う新しいトリガーも作れる
- 直接呼び出すと ACL 検査がトリガー専用の制約より先に走る。EXECUTE の無いロールは `42501 permission denied for function`、オーナーは `0A000 trigger functions can only be called as triggers`。この違いで「GRANT 層で拒否されている」ことをテストで区別できる
- 拡張が所有する関数（`net.http_post` など）は pg_dump に出ず、リモートの版も CLI の読み取り専用 dump では確かめられない。「net を含まない search_path のセッションから既に動いている」ことは net が不要なことしか示さない（それらのセッションは public / extensions を含む）。空の search_path で動く根拠は、ローカルの pg_net 0.14.0 の定義（SECURITY DEFINER + SET search_path = net、内部名は修飾済み）とテストでの実測で立て、本番はオーナーの適用後確認（タグ付きメッセージで記録が作られる）で確かめる

### ローカルの `supabase db reset` は seed のメッセージを本番の Edge Function に送る
- `call_parse_message_tags()` は本番の parse-message-tags の URL を直書きしており、Seed.sql は on_message_insert を有効にしたまま messages を 6 件 INSERT する。reset 後の `net._http_response` に本番からの `200 {"success":true}` が 6 件残っていた。本番の notification_logs にも Seed.sql 由来の行が残る（PR #89 で是正。Vault の project_url が無い環境では送らない）。#89 が入るまでは、隔離スタックでも `supabase db reset --no-seed` を使う
- テストが BEGIN...ROLLBACK 内なら pg_net のワーカーは未コミットのキューを読まないので送信されない。ローカルで messages を**コミットする**操作（REST 経由の INSERT・content の更新を含む）は本番を叩くので、QA データはトリガーを無効にしてから入れる

### 隔離スタックのポートは作業中に他セッションに取られる
- 5572x で `supabase start` しようとした直前に、別セッションが同じ帯で起動していて `port is already allocated` で失敗した。起動直前に `lsof -iTCP:<port> -sTCP:LISTEN` で空きを確かめ、他セッションと被りにくい帯（今回 5872x）を使う

### auto mode では worktree への `assets/.env` のコピーが拒否される
- Mobile の `flutter test` は `assets/.env` が無いと失敗するが、auto mode ではコピーが Credential Leakage として拒否された。Dart の変更が無い DB 側の PR では、Mobile の呼び出し経路を PostgREST 経由（顧客の JWT で RPC）で確かめて代替した

### 並行ブランチが同じ関数・同じ migration 版を触るときは「どちらの順でも適用できる」形にする
- 同じ日に 3 つのセッションが `20260922000000`（列ガード）/ `20260922000100`（parse-message-tags、PR #89）/ 本作業を作っており、本作業は当初 #89 と同じ `20260922000100` だった。着手時だけでなく**引き渡し直前にも** `git worktree list` と各 worktree の `supabase/migrations/2026MMDD*`、`gh pr list` で並行作業の版と対象関数を確かめる
- 同じ関数を「本体は変えない ALTER」と「本体を作り直す CREATE OR REPLACE」で触る場合、ALTER 側のガードに「既に目的の状態（search_path 空）なら通す」を足すと、どちらが先に入っても壊れない。テストも、相手が本体を差し替えた後に成り立たない検査（URL・md5・INVOKER）だけを本体の md5 で条件分岐し、自分の migration が保証する不変条件（search_path・ACL・トリガーの発火）は無条件に残す
- 確認は `supabase db reset --no-seed` で両方の順序（相手の migration を後から psql で流す／両方置いて reset）を実際に流して行った
- それでも**二度目の衝突**が起きた: 本 PR の版を 000200 に振り直した後、#90 も 000000 → 000200 に振り直してマージされ、フェーズ番号 5.8 も重なった（git は別ファイル名なので衝突を検出せず、PR の docs だけがコンフリクトした）。並行作業がすべてマージ・リモート適用された後に、リモート最新（20260922200000）より後ろの 20260923000000 へ振り直して解消した。**振り直すなら「今日の日付＋リモート最新より後ろ」にし、他ブランチの版の間に割り込ませない**。rebase 後は `supabase migration list --linked` の Local 列と Remote 列を読み違えない（Local が空の行は「リモートにあって手元のブランチに無い」）

### search_path のピンは DB にしか無い — 作り直すときに黙って外れる
- ALTER で固定した 8 本は、repo のどの CREATE 文にも `SET search_path` が書かれていない。今後これらを `CREATE OR REPLACE` するときに SET 句を書き忘れると、ACL は残ったままピンだけが外れ、Advisor の 0011 が戻る。作り直すときは `SET search_path = ''` を必ず書き、ガードの md5 とテストの pin も更新する
- Supabase の default privileges により、public に新しく作る関数には anon / authenticated / service_role の EXECUTE が付く。トリガー関数を新設したら毎回 `REVOKE ALL ... FROM PUBLIC, anon, authenticated, service_role` を書く
- Advisor の 0029（authenticated が実行できる SECURITY DEFINER）は、意図して authenticated に開いた関数（calculate_achievement_rate / mark_messages_as_read / get_my_sessions / get_alert_detection_status / can_edit_message）で残り続ける。適用後の確認は「対象の関数について」出る・出ないで書く（全体の件数で書くと、正しい適用でも失敗に見える）

## 記録→指導動線（フェーズ9.3、2026-09-23）で得た知見

### 「その記録はどの経路で来るか」を設計の前に確かめる
- カタログ 6-A の MVP は「記録サイドパネルの引用返信」だったが、サイドパネルの記録カードは **messages 配列から抽出したタグ付きメッセージ** であり、睡眠は HealthKit / 手動で `sleep_records` に直接入る（`message_id` も `#睡眠` タグも無い）。そのため MVP どおりに作っても「睡眠→指導」の動線にはならなかった
- 対策: 記録種別ごとに「どのテーブルに・どの経路で・メッセージを伴うか」を最初に表にする。睡眠は顧客詳細からのディープリンク（`/message?clientId=…&record=sleep:…`）+ 本文先頭の平文引用にし、`messages.metadata` の規約新設と Mobile リリースを避けた

### 同じ数字を別画面で出すなら、計算を純関数に切り出して両方から呼ぶ
- 「睡眠（直近7日）」カードの平均と、メッセージ画面の `sleep:7d` の引用文が食い違うと信用を失う。`SummaryTab` の `useMemo` を `summarizeRecentSleep(records, now)` に切り出し、両方がそれを呼ぶようにした（挙動は不変、テスト 12 本）
- 平均を「時間」に変換してから `* 60` で分に戻すと浮動小数の往復で `61.5 → 61.4999…` になり丸めが 1 分ずれる（2〜7 日の総当たりで 88 組）。**平均は元の単位（分）で持ち、その単位で丸める**
- `Object.freeze` した値を可変の型で返すと tsc は通るが実行時に TypeError になる。凍結するならフィールドに `readonly` を付ける

### URL クエリの文法は厳格に、未知の値は無視して URL から落とす
- `record=` は `sleep:YYYY-MM-DD` / `sleep:7d` だけを受け付け（正規表現 + `parseISO` + `format` の往復で暦日を検証）、それ以外は `console.warn` のうえ `router.replace` で落とす。値（睡眠時間など）は URL に載せず日付だけにする
- 消費後の `router.replace` は同じ pathname なので `client_id` の effect は再実行されないが、`{ scroll: false }` を渡さないと Next がページ先頭へスクロール／フォーカスしようとする
- 取得中に別の顧客へ切り替わる競合は、`cancelled` フラグに加えて `selectedClientRef.current?.client_id === cid` を set の直前で照合する（StrictMode の二重実行にも効く）

### `.env.local` 無しでログイン必須画面を QA する（隔離スタック + 合成 Cookie + 内蔵ブラウザ）
- scratchpad に `supabase/` をコピーして `project_id` とポート（587xx）を変え、studio / inbucket / analytics / edge_runtime と seed を無効にして `supabase start`。共有スタック（54321〜）には触れない
- admin API でテスト用トレーナー・顧客を作り（`clients.client_id` = 顧客の auth id）、`docker exec … psql` でデータ投入（`on_message_insert` / `on_message_update` だけ DISABLE）。`grant_type=password` でセッションを取り、Cookie `sb-127-auth-token` = `base64-` + base64url(JSON)
- dev server は `NEXT_PUBLIC_SUPABASE_URL=http://127.0.0.1:<port>`（`localhost` だと Cookie 名が `sb-localhost-…` になり不一致）で `pnpm dev -p 3100`。内蔵ブラウザで `/login` を開いて `document.cookie` に入れれば、Google ログインもユーザー操作も無しで保護ページに入れる
- 内蔵ブラウザの癖: `find` はボタン本文ではなく `title` / `aria-label` で当たる。`key` は `"Enter"`（`"Return"` は送信されず、アプリの不具合と誤認しかけた）。`get_page_text` の URL は origin だけなので、クエリは `location.href` で確認する
- 終了時は `supabase stop --no-backup`（scratch の qa-stack から）と dev server の停止を忘れない

## 睡眠悪化アラート（フェーズ9.1 拡張③、2026-10-03）で得た知見

### 睡眠の「平均の比較」は1晩の外れ値で成立してしまう
- カタログの「直近7日の平均睡眠が前週比 −1時間」をそのまま実装すると、範囲内の値（例: 前の窓に1晩だけ 803分）でも平均の差が −60 になる。体重の外れ値除去（14日の中央値 ±15%）は、日ごとの揺れが大きい睡眠（実データの p10〜p90 で ±約25%）では普通の晩まで落とす
- 窓ごとの代表値を中央値にすると、1晩の外れ値では動かず、直近の窓の半分以上が短くなったときだけ成立する。`percentile_cont` は double precision を返すので、`::numeric` にキャストしてから丸める（double のままだと偶数丸めになり、`round(x, 2)` も書けない）

### 複数条件の OR で検知するときは「解消」の条件を表にする
- 「どちらかが成立で detected、どれかが解消で cleared」と素直に書くと、到着遅れで睡眠時間が評価できない日（直近3晩）に目覚め評価だけで解消し、翌日に新しい行が作り直される（対応済みが閉じては開く）
- 条件ごとに「なし / 不足 / 成立 / 保留 / 解消」の5状態を持ち、全体を順序付きの規則と5×5の表で決めた。テストが固定しているのは25マスすべてではなく代表的な組み合わせ。規則の順序で結果が変わるマス（不足 + 成立・成立 + 保留・保留 + 成立は detected、保留・不足 + 解消は unknown。登録直後で前の窓が空の顧客を含む）を必ず入れる。入れないと、規則1と規則2を入れ替えてもテストが通る。「データはあるが足りない」は解消を止め、「データが無い」は止めない

### 既存関数を CREATE OR REPLACE する migration はドリフトガードと末尾の権限検査で挟む
- 先頭で `md5(prosrc)` が期待値と一致することを確かめる（リモートで誰かが直していたら止まる）。期待値はローカルとリモート（MCP の読み取り）の両方で取って一致を確かめてから書く
- 末尾で `'search_path=""' = ANY (proconfig)` と `has_function_privilege`（PUBLIC / anon / authenticated / service_role）を検査する。`proconfig::text` で比べると失敗する
- ガードがあるので同じ DB に2回は流せない。開発中は scratch の隔離スタックで `rsync --delete` → `supabase db reset`（必ず scratch のディレクトリで実行）を回す。下書きの検証は `BEGIN;` + migration + テスト（テスト末尾の ROLLBACK で巻き戻る）でできる

### テストが「評価の行数」を数えていると、種別を足したときに落ちる
- 既存の検知テスト case (e) は「監視対象は2行」を数えていた。新しい種別を足すタスクで一緒に直さないと、そのコミットでは既存テストが落ちる

### 全ページの layout から読まれる純関数に、重い依存を足さない
- `describeAlert` は `(user_console)/layout.tsx` → `triageLabels` → `detectionStatus` 経由で全ページに載る。date-fns とロケールを読む `sleepQuote` / `recordQuoteRef` を import すると、/settings の First Load が 206 → 218 kB に増えた
- 依存の無い小さなモジュール（`formatSleepMinutes.ts` / `recordQuoteLink.ts`）に分け、元のファイルから再 export して 207 kB に抑えた。`next build` の First Load を変更の前後で比べる

## Web Push の土台（フェーズ9.1 拡張 push の PR1、2026-10-04）で得た知見

### 手順書の「出力例」に本物の鍵を貼ると、それがそのまま本番の鍵になる
- 2026-02 に書かれた `fit-connect/docs/SETUP_PUSH_NOTIFICATIONS.md` の「出力例」の VAPID の公開鍵・秘密鍵の組が、2026-10-04 に Edge Functions へ登録された鍵と同じだった。リポジトリは PUBLIC で、秘密鍵が develop / main と履歴に残っていた（PR1 で手順書から消し、オーナーに鍵の作り直しを依頼）
- 手順書の例には、実際に生成した値を貼らない。`<公開鍵>` のような置き換え文字にする
- secrets の値を見ずに「この値と同じか」を確かめるには、`supabase secrets list` の DIGEST（値の SHA-256）と、疑わしい値の `shasum -a 256` を比べる。どちらの値も画面に出さない
- 漏れた鍵は作り直す。履歴を書き換えても、既に読まれた鍵は取り消せない。VAPID は購読がまだ無いうちなら、作り直しても誰も困らない

### 通知の宛先を user_id だけで引くと、兼務アカウントで顧客宛とトレーナー宛が混ざる
- 修正前の `_shared/push.ts` に同じデータ（同じ uid に trainer の web_push 行と client の ios 行）を流すと、顧客宛の通知がトレーナーのブラウザにも届いた（`sent=1/2`）。`device_tokens` は `user_type` でも絞る（PR1 で修正）

### Web Push の通しの確認は、HTTPS の受け口とホストの Deno で行う
- `npm:web-push` は URL のスキームを見ずに常に `https.request` で送るので、HTTP の受け口には届かない
- Deno の `--unsafely-ignore-certificate-errors` は、`node:https` を通る web-push には効かない。自己署名証明書を `DENO_CERT=<PEM のパス>` で信頼させる（`--allow-sys` も要る）。**ただし Deno の版で違う**: 2026-10-12 の Deno 2.9.6 では `DENO_CERT` が効かず、`NODE_EXTRA_CA_CERTS=<PEM のパス>` で通った（PR2 の節）
- macOS の LibreSSL で EC 鍵を作ると、曲線のパラメータが明示形式になって Deno に拒まれる。`openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -pkeyopt ec_param_enc:named_curve` で作る
- `supabase functions serve` は Docker の中で動き、ホストの 127.0.0.1 の受け口に届かない。関数や `push.ts` を呼ぶスクリプトは、ホストで `npx -y deno run` で動かし、隔離スタックの URL とキーを環境変数で渡す

### 内蔵ブラウザで通知まわりの画面を確かめるときの差し替え
- 内蔵ブラウザは `Notification.permission` が最初から `'denied'` だが、`configurable` なので `Object.defineProperty(Notification, 'permission', { get: () => 'granted', configurable: true })` で差し替えられる。`navigator.serviceWorker` の `getRegistration` / `ready` も同様に差し替えられる
- 差し替えはリロードで消えるので、サイドバー（`router.push`）で画面を移ってコンポーネントをマウントし直す
- `window.fetch` を差し替えるときは、Next.js のルーターが `URL` オブジェクトを渡すので `String(input instanceof Request ? input.url : input)` で URL を取る。`input.url` だけだと RSC の取得が例外になり、ブラウザの通常の遷移（リロード）に落ちて差し替えが消える

## 朝のまとめ通知（フェーズ9.1 拡張 push の PR2、2026-10-12）で得た知見

### Deno の `node:https` は、keep-alive 接続の上の timeout を黙って送り直す — web-push には keep-alive しない agent を渡す
- ホストの Deno 2.9.6 で、同じホストへ先に1通送った後に応答しない宛先へ送ると、`timeout` で接続を destroy した後に 'error' を出さず、同じ要求を新しい接続で送り直した（受け口に同じ要求が2回届いた）。送り直しには `timeout` が効かず、`sendNotification` が返らないまま `notification_logs` の行が `pending` で残った
- push サービスのホストは購読間で共通（Chrome は fcm.googleapis.com）なので、本番でも接続は使い回される。`web-push` の送信オプションに `agent: new https.Agent({ keepAlive: false })` を渡すと、timeout で 'error' になり送り直しも起きない（`_shared/push.ts`。Supabase の Edge Runtime で同じことが起きるかは未確認だが、害は無い）
- `timeout` を付けたら、「応答しない受け口」に**2通目として**送るケースまで確かめる。1通目だけの確認では接続の使い回しが起きず、見逃す

### Deno 2.9.6 では `DENO_CERT` が `node:https`（web-push）に効かない
- 自己署名の HTTPS 受け口へ送るとき、PR1（2026-10-04）の手順の `DENO_CERT=<PEM>` では証明書エラーのままだった。`NODE_EXTRA_CA_CERTS=<PEM>` で通った。Deno の版で挙動が変わるので、通らなければ両方を試す

### git ルートに追跡されていない `package.json` / `pnpm-lock.yaml` / `node_modules` があると、Deno と Web の検証が壊れる
- `deno check` が `npm:openai` の型解決で失敗する。`--node-modules-dir=none` を付けて回避した
- Web の `next lint` と `next build` の中の lint が `eslint-plugin-react-hooks` を見つけられずに止まった。`NODE_PATH=$PWD/node_modules/.pnpm/node_modules` を付けて回避した（原因がルートの余分な lockfile かは未確認）
- 検証が見慣れない理由で落ちたら、先に `git status` で git ルートの追跡されていないファイルを見る

### 隔離スタックで cron の負の対照を作るときは `cron.alter_job(command := ...)` を使う
- `UPDATE cron.job SET command = ...` は permission denied になる。トランザクションの中で `cron.alter_job(jobid, command := ...)` で書き換え、テストを流して ROLLBACK する

### Service Worker からの postMessage はページ側で模せる。`public/sw.js` は vm で vitest から読み込める
- ページで `navigator.serviceWorker.dispatchEvent(new MessageEvent('message', { data: { type: 'notification-clicked', url: '/dashboard' } }))` を流すと、SW からの `postMessage` を受けたときと同じリスナーが動く（内蔵ブラウザで「通知のクリックで取り直す」を確かめられる。実機の SW からの送信は本番でしか確かめられない）
- `public/sw.js` は Node の `vm` で読み込める。sandbox に `self`（sandbox 自身）・`location`・`URL`・`clients` / `self.clients`（同じオブジェクト）・`registration`・`addEventListener` を渡す。vm の中のオブジェクトは別の realm なので、比較は `toEqual` にする（`toStrictEqual` は落ちうる）

### zsh ではコマンドを入れた変数が単語分割されない — 負の対照は bash スクリプトで流す
- `DB="docker exec -i <container> psql -U postgres -d postgres"; $DB -f ...` は、zsh では `$DB` が単語分割されず、全体が1つのコマンド名として扱われて失敗する。負の対照のように同じコマンドを何度も流すものは、scratch の bash スクリプトに書いて `bash <script>` で実行する

## メッセージ通知のクリックで会話を開く（フェーズ9.1 拡張 push の続き、2026-10-12）で得た知見

### 「同じパス名のタブは移動しない」の下では、クエリの違いはページ側で読む
- sw.js はパス名だけでタブを照合し、前面に出したタブへ `notification-clicked` の `url`（クエリ付き）を送る。`/message?clientId=…` の違いは移動では反映されないので、ページが `url` を読んで選び直す。sw.js は変えずに済んだ（タブが無いときは `openWindow` の `?clientId=` で開く）
- 新しい payload を出す前に、古いクライアントがそれをどう読むかを確かめる。本番 main の古い sw.js は `payload.url` しか読まないので、`data.url` を足しても今と同じ `/message` が開く。だから Edge Function を先にデプロイしても退行しない

### 自動で会話を切り替えるなら、先に書きかけを数える
- メッセージ画面のサイドバーの切り替えは、入力欄の文字・添付画像・返信先を次の顧客へ持ち越す（引用だけ捨てる）。通知のクリックで自動に切り替えると、別の顧客宛ての書きかけをそのまま送りやすいので、書きかけがあれば切り替えず案内を出した（オーナー決定）
- URL から導いた「準備中」（`record` が URL にあって引用のチップがまだ無い）は書きかけに入れない。取得に失敗すると `record` が URL に残り、ずっと書きかけの扱いになる

### ヘッダー直下のバーは、細いチャット欄で確かめる
- メッセージ画面は左の顧客一覧（288px）と右の記録パネル（384px）が既定で開くので、ウィンドウ幅 1024px でチャット欄は 272px しかない。ボタンの組を `shrink-0` で横に並べると、文言が数十 px に押しつぶされて1文字ずつ縦に折り返された
- `flex-wrap` + 文言に `basis-48 grow min-w-0`（基準 12rem）+ ボタンの組に `ml-auto` にすると、狭いときはボタンが次の行に回る。内蔵ブラウザの既定の幅（1024px）と 1440px の両方で見る

### Web Push の受け口の復号は Node の標準の crypto だけで書ける
- aes128gcm（RFC 8188 / 8291）: 本文の先頭（salt 16 バイト・rs 4・idlen 1・送信側の公開鍵 65）を読み、`hkdfSync('sha256', ECDH の共有鍵, auth, 'WebPush: info\0' + 受信側の公開鍵 + 送信側の公開鍵, 32)` で IKM、`hkdfSync('sha256', IKM, salt, 'Content-Encoding: aes128gcm\0', 16)` で CEK、`'Content-Encoding: nonce\0'` で 12 バイトの NONCE を作る。`aes-128-gcm` で復号し、末尾の 0 を落として区切りの `0x02` の前までが本文。追加のパッケージ無しで、通しの確認で data の中身（今回は `url` の有無）を確かめられた
- 鍵は `createECDH('prime256v1')` で作る（秘密鍵が 32 バイトでなければ作り直す。web-push は 32 バイト以外の VAPID の秘密鍵を拒む）
- メッセージ通知は `ttlSeconds` を渡していないので、受け口で見た `TTL` は web-push の既定の 2419200 秒（4週間）だった（朝のまとめは 12 時間）。ブラウザを長く閉じていると、古いメッセージ通知が後から届きうる（今回は変えていない）

### プレビューの launch.json は、セッションを開いたフォルダのものが読まれる
- このセッションのフォルダ（git ルートの親の `~/Documents/FIT-CONNECT`）の `.claude/launch.json` が読まれた。git ルートの `.claude/launch.json` に足した構成は見つからず、既定の `web`（`.env.local` を読む＝本番の Supabase）が起動した（操作する前に止めた）。隔離スタック向けの構成は読まれる側（追跡されていない親）に一時的に足し、終わったら元に戻す
- dev server を隔離スタックへ向けるには、`runtimeExecutable: "env"` で `NEXT_PUBLIC_SUPABASE_URL` / `NEXT_PUBLIC_SUPABASE_ANON_KEY` / `SUPABASE_SERVICE_ROLE_KEY` / `NEXT_PUBLIC_DEV_LOGIN_EMAIL` / `NEXT_PUBLIC_DEV_LOGIN_PASSWORD` を渡す（Next は既にある環境変数を `.env.local` で上書きしない）。テストログインのボタンもそのまま使える。起動したら、通信先が `127.0.0.1:<ポート>` だけであることを `performance.getEntriesByType('resource')` で確かめてから操作する

## 朝のまとめ通知のリリース（フェーズ9.1 拡張 push、2026-10-12〜18）で得た知見

### Vercel の本番は main、develop は Preview — 「Web を main へリリース」は develop 全体を出すことになる
- Vercel の本番（Production）は main から作られ、develop の push はすべて Preview（Vercel 認証で保護。ブランチ固定 URL `https://fit-connect-git-develop-100-hoshiyuu0320s-projects.vercel.app`）。最後の本番デプロイは 2026-04-26 だった
- 手順書の「Web を main へリリース」は、その PR の Web だけでなく develop の未リリース分をまとめて出す（2026-10-12 時点で 63 コミット・`fit-connect/src` の 222 ファイル。課金画面・特商法・「今日の対応」など）。オーナー決定で main へは出さず、Web Push は Preview で確かめた
- 手順を書く前に、本番がどのブランチのいつのデプロイかを GitHub の Deployments API で確かめる: `gh api "repos/hoshiyuu0320/fit-connect/deployments?environment=Production"`

### develop に「DB の変更が先に要る Web」が入っているときは、Preview で触る前に migration を当てる
- develop の Preview には PR2 の Web（通知設定の `client_alert` のトグル）も入っていて、migration で CHECK を広げないと保存が失敗する。設計書の順序（PR1 のリリース → PR2 の migration）を組み替え、PR1 の手順0 で Preview の設定画面を触る前に PR2 の migration を当てた
- 送信を伴わない migration（CHECK の追加と無効の cron の登録）は先に当ててよい

### Supabase CLI の `403 … database_write` は、シェルの `SUPABASE_ACCESS_TOKEN` が原因
- `unexpected login role status 403 … database_write` で CLI が止まった。シェルの `SUPABASE_ACCESS_TOKEN`（MCP 用の読み取り専用トークン）が、CLI の保存トークンより優先されるため
- そのターミナルで `unset SUPABASE_ACCESS_TOKEN` してから実行する

### 同じブラウザ・同じオリジンで別のトレーナーがプッシュ通知をオンにすると、購読は後のトレーナーに移る
- 10/12 21:34 にテストトレーナーで Preview の購読を作った後、23:52 にオーナー自身のトレーナーアカウントがオンにしたため、テストトレーナーの購読が残らなかった（設計書 §7.6 の仕様どおり）。10/16 06:00 にテスト用の顧客の記録途絶が出たが、06:10 のテストトレーナー宛ては `skipped` / `no_tokens` になった
- テスト用アカウントで通知を待つ前に、そのトレーナーの `device_tokens`（`platform = 'web_push'`・`user_type = 'trainer'`）の行を確かめる

### 読み取り専用の MCP でも、翌朝の確認に要る表は読める
- `net._http_response`（6 時間で消える）・`cron.job_run_details`・`notification_logs` は読めるので、翌朝の確認は Claude ができる
- `client_activity_snapshot` などの SECURITY DEFINER 関数は EXECUTE が無く読めない

### iOS シミュレータで日本語を入れるときは、変換候補をタップして確定する
- `AppleKeyboards` の設定（英語キーボード）が再起動でも効かないことがある。ローマ字で打って変換候補をタップして確定する（Return は送信まで走る恐れがあるので使わない）
- `xcrun simctl pbcopy` の内容は Mac のクリップボード同期ですぐ上書きされ、オーナーのクリップボードの中身が貼られる。貼り付けで入力しない

### 記録途絶の検知をテスト用の顧客で起こすには、何もしない日を 3 日置く
- 記録途絶の検知は、顧客が送ったメッセージも「記録」に、既読などのアプリ利用も「到着」に数える
- テスト用の顧客で検知を起こすには、何もしない日を 3 日置く（10/12 の最終記録 → 10/16 06:00 に検知。見積もりどおり）

## cron 失敗の監視（統合判断7-3、2026-11-01）で得た知見

### pg_net の番号は巻き戻る — `request_id` に一意制約を付けない
- `net.http_request_queue_id_seq` は UNLOGGED で、異常終了や復元で 1 に戻る
- `request_id` に一意制約を付けて同じトランザクションで INSERT すると、本番の HTTP の cron が重複で飛ばなくなる
- 照合は `r.id = q.request_id AND r.created >= q.requested_at`
- 設計レビューで見つかった（本番の `last_value` が起動以降の要求数とほぼ一致していた）

### pg_net 0.14.0 の応答の形 — タイムアウトは `timed_out` ではなく `error_msg` で見分ける
- タイムアウトでも接続失敗でも `status_code` と `timed_out` は NULL で、見分けるのは `error_msg`（`Timeout of 60000 ms reached...`）。成功時の `timed_out` は false
- `created` は応答の到着時刻ではない（同じコミットの要求の行は、20秒後に現れる行も同じ値だった）
- 応答しない要求があっても、同じコミットの他の応答はすぐ見えた。後から別のコミットで出した要求の送信は、前の要求のタイムアウトまで遅れた（各1回の測定。原因は未確認）
- 既存の記述（このファイルの「cron の『succeeded』は HTTP の成否ではない」・`retry.ts`・`20260913000200` のコメント）の「`timed_out` になる」は不正確
- 手で書いた行を流す SQL テストだけでは分からず、通しの確認で見つかった
- 最初は「1バッチは1トランザクションなので、同じバッチの他の応答も最大60秒見えない」と書いたが、4行の `created` が同じ値だったことからの推測で、レビューの指摘を受けて実測すると誤りだった。**外部のコンポーネントの動きは、観測したことと推測を分けて記録する**

### `cron.timezone` は postmaster 設定で superuser-only
- セッションで SET できず、`service_role` には読めない（SECURITY INVOKER の関数だと確認全体が落ちる）
- 別の時刻帯で試すには `supabase_admin` で `ALTER SYSTEM` して `docker restart`

### cron の試験データの作り方
- postgres は `cron.runid_seq` を使えないので、`runid` を明示する
- `job_run_details` と `_http_response` には postgres で INSERT / DELETE でき、`cron.schedule` / `cron.alter_job` もトランザクションの中で使える
- 2引数の `cron.schedule` のジョブは `jobname` が NULL で、`'x' || NULL` が NOT NULL 違反になる

### 既存の command を書き換えるときは、書き写さず読んで置き換える
- `send-session-reminders` の `+ 1` は既存のテストが守っていなかった（今回テストも固定した）
- `regexp_replace` で先頭だけ置き換え、形が違えば止める

### 既定権限は `service_role` にも付く
- anon / authenticated だけ REVOKE しても `service_role` に全権限が残り、`UPDATE (列)` の GRANT が制限にならない
- シーケンスも同じ

### 通知の dedup キーを id の範囲で作るなら、並びは id の順にする
- `occurred_at` の順だと、後から見つかった問題が途中に入っても最初と最後の id が変わらず、送っていない問題まで通知済みになる

### 通知の tag を同じにすると、閉じている間の通知が置き換わる
- `data.tag` を問題ごとに変えないと、前の問題に気づけないまま通知済みになる

### 大量の負の対照は `BEGIN` + `pg_get_functiondef` の `replace` を `EXECUTE` + テストで回せる
- テスト末尾の ROLLBACK で戻る

### 通しの組み立て
- Docker Desktop では DB コンテナの pg_net から `host.docker.internal` でホストのスタブに届く
- 実 pg_cron は `* * * * *` で1分待てば確かめられる

## ローカル記録リマインダー（フェーズ10.1、2026-11-07〜08）で得た知見

### ローカル通知を「今日だけ止める」には、毎日繰り返す通知ではなく1回きりの通知を並べる
- iOS の繰り返し通知（時刻だけの `UNCalendarNotificationTrigger`）は開始日を指定できず、今日の分だけを取り消せない
- 7日分を1回きりで予約し、アプリを開くたびに差分を取って予約し直す（iOS は予約が64件まで）
- 通知の ID は「今日から何日目か」ではなく日付で決める。日数で決めると毎朝すべての ID がずれて全件を取り消し・予約し直しになる（実装のエージェントの指摘で直した）

### Android の flutter_local_notifications の予約一覧は OS ではなくプラグイン自身の保存を読む
- `pendingNotificationRequests()` は FLN の SharedPreferences を読むだけ。強制停止やバックアップからの復元で OS のアラームが消えても「予約済み」に見える（エミュレータで再現: 強制停止後に OS のアラーム 0件・FLN の保存 13件）
- 差分だけで予約し直すと鳴らないので、Android は起動してログインしたときに全件を予約し直す（同じ ID で予約し直すとアラームと保存の両方が置き換わる）
- iOS の一覧は OS（`UNUserNotificationCenter`）を読むので差分でよい

### Android の厳密でないアラームは最大1時間遅れる
- `inexactAllowWhileIdle` の配信の幅は「予約時点から発火までの時間の 75%・上限1時間」。数分先なら +3〜7分、翌日以降なら +1時間（`adb shell dumpsys alarm` の `window=`）
- 正確にするには `SCHEDULE_EXACT_ALARM`（Android 14 以降は既定で拒否）が要る。設計書に「数分遅れる」と書いていたのは過小で、実測で直した

### iOS で firebase_messaging と flutter_local_notifications を併用すると、ローカル通知のタップが届かない
- firebase_messaging が `UNUserNotificationCenter` の delegate になり、元の delegate が無いので FLN にタップが回らない
- AppDelegate の `didFinishLaunchingWithOptions` で `UNUserNotificationCenter.current().delegate = self` にすると、FlutterAppDelegate が両方のプラグインに回す（FCM の表示・タップは変わらない）

### 通知から画面を開くときは、上に重なった画面を閉じる。ただし閉じられない画面は残す
- タブだけ切り替えると、設定のサブ画面などが上に残って切り替わった先が見えない（シミュレータの QA で見つかった）
- `popUntil` は `PopScope(canPop: false)` を無視するので、`route.popDisposition == RoutePopDisposition.doNotPop` の画面（同意・強制アップデート）で止める。名前だけで同意を除くと、強制アップデートを飛ばせてしまう（修正のエージェントの指摘）

### Android 13 以降は「まだ聞かれていない」が「拒否」に見える
- firebase_messaging は Android で `notDetermined` を返さない。既存の利用者が通知を一度も許可していなければ `denied` に見えるので、オンにする操作のときは Android では聞き直す（何度も断った人には OS がダイアログを出さない）

### シミュレータ・エミュレータでの通知の確かめ方
- iOS: 画面を見ている間に届いた通知は、通知センターの履歴側に入る。カバー画面を上にスワイプしないと見えない（「届いていない」と見誤りかけた。OS のログ `log show --predicate 'process == "SpringBoard"'` の `Deliver local notification` で配信を確かめられる）
- iOS: カバー画面の通知をタップすると横にずれる操作になりやすい。右にスワイプして出る「開く」を押す
- Android: この Mac（macOS 27）では adb のサーバーが libunwind のエラーで落ち、Bash の呼び出しごとに offline から始まる。各コマンドの前に `adb devices` が `device` になるまで待つ小さなスクリプトで包む。`flutter run` の接続は失敗するが、アプリは動くので logcat でログを読む
- Android: メモリ不足でのプロセス終了は `adb shell run-as <package> kill -9 <pid>` で再現できる（`am kill` では残ることがある）。強制停止は `am force-stop`（アラームも消える）

## Vercel のビルドが Google Fonts の応答で落ちる件（フェーズ8.6、2026-11-14）で得た知見

### `next/font` のエラーは、まず Google の応答を疑う
- スタックが `next/dist/compiled/@next/font/dist/google/loader.js` だけで `Cannot read properties of null (reading '1')` なら、Google Fonts がフォントの URL を拡張子なし（`fonts.gstatic.com/l/font?kit=…`）で返した回（vercel/next.js#99114）
- 同じ中身でも成否が分かれ、Web に触れていない PR でも落ちる（2026-11-14 は #116 が成功し、53秒後の #117 が失敗）。手元から Next と同じ User-Agent で16回問い合わせても再現しなかった
- 再現は、拡張子なしの URL を混ぜた偽の CSS で loader を直接呼ぶ。`fetch-css-from-google-fonts` と `fetch-font-file` の exports を書き換えれば、ネットワークなしで赤 → 緑が見られる

### Vercel の pnpm の版はビルドログで確かめてから patch を足す
- lockfileVersion 9.0 は pnpm 9 と 10 のどちらで読まれるかがプロジェクトで違う（Vercel のドキュメント）。この Web は `packageManager` の pnpm 10.32.1 で、ログの "Detected `pnpm-lock.yaml` version 9 generated by pnpm@10.x from package.json#packageManager" の行で分かる
- pnpm 10 は lock ファイルに patch の sha256 を書く。pnpm 9 が同じ lock ファイルを `--frozen-lockfile` で通すかは確かめていない（版が違うなら先に確かめる）
- Vercel のビルドログは見えている行しか読めない（仮想化されたリスト）。上にスクロールしてから `find` で探す

### pnpm の patch は版を固定で当たる — next を上げる前にパッチを片付ける
- `next@15.5.12` 以外に解決されると `ERR_PNPM_UNUSED_PATCH` で install が止まる（`allowUnusedPatches` は既定で無効）
- 16.4 以降に上げるならパッチと `patchedDependencies` を消す。15.5 系の別の版なら `pnpm patch next@<版>` で作り直す

## Android の Health Connect 連携が動いていなかった不具合（2026-11-08、`fix/android-health-connect-activity`）で得た知見

### health プラグインは `FlutterFragmentActivity` が必須 — `FlutterActivity` のままだと権限画面が一度も開かない
- health 11.x は `onAttachedToActivity` で `activity as ComponentActivity` にキャストし、`registerForActivityResult` で Health Connect の権限画面を開く（README の「Android 14」節）
- `FlutterActivity` だと起動時に `GeneratedPluginRegistrant: Error registering plugin health ... ClassCastException` が出る。例外は登録処理が握りつぶすのでアプリは普通に動き、`requestAuthorization` は `FLUTTER_HEALTH: Permission launcher not found` を出して即 false を返す（画面には「設定アプリからヘルスケアの権限を許可してください」が出るだけ）
- Android の起動時の logcat で `GeneratedPluginRegistrant` の行を確かめる
- `FlutterFragmentActivity` に変えても、他の18プラグインはコード上すべて動く（Activity の型のキャストは health と mobile_scanner の `LifecycleOwner` だけ）。エミュレータ（API 37）でディープリンクの singleTop、戻る、image_picker の結果の受け取りも確認した
- 挙動の差: Android 12〜15 で最初の画面から戻ると、Activity を終了せずタスクを背面へ移すようになる（コードからの推測。手元に API 31〜35 のイメージが無く未確認。API 37 では変更前後とも終了する）

### Health Connect の権限名はデータ型ごと — 体重は `READ_WEIGHT`
- マニフェストに `READ_BODY_MEASUREMENTS` を宣言していたが、この権限は存在しない（SDK 37 の `HealthPermissions` にも端末の `pm list permissions` にも無い）。Health Connect の画面で体重が「Body measurements」の下に出るので取り違えやすい
- 宣言していない権限は許可画面に出ず、許可できない。権限名はプラグインの型→記録クラス（`HealthPlugin.kt` の `mapToType`）から決める（WEIGHT → `WeightRecord` → `READ_WEIGHT`、SLEEP_* → `SleepSessionRecord` → `READ_SLEEP`）
- README の `<queries>`（`com.google.android.apps.healthdata` と rationale の intent）と、MainActivity の `androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE` の intent-filter も入れる（Android 13 以下で Health Connect が APK の端末向け）

### `SLEEP_IN_BED` は iOS 専用 — Android では代わりに `SLEEP_SESSION` を読む
- health 11.1.1 の Android の型（`dataTypeKeysAndroid`）に `SLEEP_IN_BED` は無い。要求に含めると、`requestAuthorization` と `hasPermissions` は `FLUTTER_HEALTH::ERROR: Datatype SLEEP_IN_BED not found in HC` を出し、権限画面を出さずに false を返す。`getHealthDataFromTypes` は `HealthException` を投げる。体重と一緒に要求すると体重も失敗する
- 型の一覧は OS ごとに `dataTypeKeysAndroid` / `dataTypeKeysIOS` で確かめる
  - `HealthRepository._sleepTypes` で OS ごとに分けた
  - Android は `SLEEP_SESSION`（`SleepSessionRecord` 全体。権限は `READ_SLEEP`）を読み、就寝・起床の範囲に使う。iOS の `SLEEP_IN_BED` と同じ扱い
- Android の `SLEEP_DEEP` などは、セッションの `stages` から1ステージにつき1点で返る。`SLEEP_ASLEEP` は「睡眠中（種類なし）」のステージだけ
- ステージは任意なので、ステージの無いセッションは `SLEEP_SESSION` にしか出てこない。ステージの合計が 0 のときだけ、セッションの長さを睡眠時間にする

### Android の `requestAuthorization` は「1つでも許可済み」で true になる — `hasPermissions` で確かめ直す
- health 11.1.1 の Android は、権限画面の結果が空でなければ true を返す（`HealthPlugin.kt` の `onHealthConnectPermissionCallback`）。結果は「要求した権限のうち許可済みのもの」で、前から許可していたものも入る
- そのため、体重を許可済みのまま睡眠を拒否しても true になり、睡眠のスイッチがオンになった。同期では `hasPermission(forSleep: true)` が false なので何も取り込まれず、エラーも出ない
- `hasPermissions` は、要求したものが全部許可済みのときだけ true を返す（`containsAll`）
  - Android では、`requestAuthorization` が true のあと `hasPermissions` で確かめ直す
  - iOS は読み取り権限の状態を教えないので、確かめない
- 複数の型を1回で要求する箇所（睡眠のスイッチ、オンボーディングの一括連携）で起きる。体重だけの要求では起きない

### 睡眠を点ごとの起床日でまとめていた — 0 時（JST）より前に終わるステージが前日に入っていた（2026-11-14 に修正、iOS も同じ）
- `getSleepData` は、各点の `dateTo` の JST 日付でまとめていた。23 時に寝た夜のうち、0 時より前に終わるステージは前日のキーに入る（2026-11-08 にテストで確認）
  - その夜の睡眠時間は、その分短くなる
  - 前日に記録が無ければ、前日に短い記録ができる
  - 前日に記録があれば、前日の起床時刻が夜の 23 時台にずれ、合計が増える
  - 前日がステージの無いセッションだけの日は、合計が 0 時前のステージの分だけになる（ステージがあるとセッションの長さを使わないため。7 時間が 40 分になる）
- Android では 0 時をまたぐ `SLEEP_SESSION` が起床日に入るので、就寝時刻は正しく出る。ただしステージの分は同じように前日に入る
- 直し方（`fix/sleep-night-grouping`）
  - 点を `dateFrom` の順に並べ、隙間が 3 時間未満なら同じ晩にまとめる。その晩の起床（最も遅い `dateTo`）の JST 日付で分ける
  - 日付は、点ではなく、まとめた晩に対して決める。点ごとに決めると、ひと晩が日付の境目で割れる
  - 同じ起床日に晩が複数あれば、合計が最も長い晩を1件にする（昼寝は足さない）。寝ている途中に同期して、0 時前に終わった分だけが先に読めても、前の晩の正しい行を上書きしない
  - 取得は startDate の 2 日前から読み、起床が startDate の JST 日付より前の晩は返さない。health 11.1.1 の iOS は `.strictStartDate`（開始時刻で絞る）で読むので、同期の範囲（今 − 30 日）の始まりが夜の途中だと、その夜の前半が抜けていた
- 同期は upsert だけで、行を消さない。まとめ方を直しても、新しいまとめ方で晩が無くなった日の行は残る
  - 直したあとの同期で上書きされる: 直近 30 日のうち、晩がある日の行
  - 残る: 晩の無い日にできた短い記録、30 日より前の行、同期しなくなった端末の行
  - 残す（オーナー決定 2026-11-14）。本番の睡眠は実質テストデータで、10/3 の集計では 2 時間未満の行は 0 件だった

### Android エミュレータの QA で詰まったところ
- `fvm flutter run` がエミュレータを `Android null (API null) (unsupported)` と見て起動できない（adb サーバーが落ちて getprop に失敗する）。`fvm flutter build apk --debug --dart-define-from-file=dev_login.json` で同じ検証用ビルドを作り、`adb push` → `adb shell pm install -r` で入れる（`adb install` は転送中に接続が切れやすい）。入ったものは `pm path` の base.apk の sha256 で照合できる
- Android 17 では、起動中のアプリを更新すると「アプリが更新されました」画面（`PackageUpdateActivity`）が出て、アプリは後から立ち上がる。起動時の logcat は `am force-stop` → `logcat -c` → `am start` で取り直す
- `uiautomator dump` は失敗しても前回の `/sdcard/ui.xml` が残り、古い画面を読んでしまう。dump の前に消す
- 権限の宣言が違う APK（変更前のビルド）を上書きすると、Health Connect の許可が外れる。比較で入れ替えたら許可し直す
- Health Connect には睡眠を手で入れられない
  - `SleepSessionRecord` を書くだけの使い捨てアプリを scratchpad に作って入れた。connect-client の `insertRecords` を使い、clientRecordId を付けて上書きにする
  - health の権限は `adb shell pm grant <pkg> android.permission.health.WRITE_SLEEP` で付けられる
  - 書き込み用アプリにも、権限の説明画面の宣言（`VIEW_PERMISSION_USAGE` の activity-alias と `ACTION_SHOW_PERMISSIONS_RATIONALE` の intent-filter）を入れる。宣言の無いアプリでは、`pm grant` で granted=true でも、読み取りが `Caller requires android.permission.health.READ_SLEEP` で失敗した。宣言を足して入れ直し、`pm grant` し直すと読めた（2026-11-14）
  - scratchpad のソースは数日で消える。11/14 には空のフォルダだけになっていたので作り直し、エミュレータに入っていた APK を同じパッケージ名で置き換えた
- ステージの合計とセッションの長さが同じになるデータでは、どちらで数えたかを画面で見分けられない。ステージを一部だけにした夜で確かめた（8 時間のセッションにステージ 225 分 → 画面は 3:45）
- 拒否をもう一度試すときは、`pm revoke` と `pm clear-permission-flags <pkg> <permission> user-set user-fixed` で未回答に戻す。Health Connect は2回拒否されると権限画面を出さなくなる（公式ドキュメントによる。今回は試していない）
- auto mode では、本番の Supabase の読み取り（execute_sql）も拒否された。テスト用クライアントの記録の有無は、アプリの画面で確かめる

## 並行して作った PR のマージ（#113〜#119、2026-11-14〜23）で得た知見

### 並行 PR は、タスク表の先頭2行と lessons の末尾でぶつかる
- どの PR もタスク表の「進捗状況」「最終更新」の行と lessons.md の末尾に書くので、先にマージされた PR とぶつかる（今回は #113・#115。#118 はコードで、#113 と同じログの行）
- 両方を残して解き、`git diff --numstat` で行数まで確かめる。解いた結果を develop と比べた差分が PR の元の差分と一致し、PR の元と比べた差分が develop 側の差分と一致すればよい
- マージの順は `git merge-tree --write-tree` で、ブランチに触らずに洗い出せる。squash マージは `git commit-tree` で積んでまねる

### ほかのセッションのブランチは、一時的な worktree から直して push する
- 作ったセッションの worktree には触らない。`git worktree add --detach` で別の場所に出して rebase し、`git push --force-with-lease=refs/heads/<branch>:<元の SHA> origin HEAD:refs/heads/<branch>` で送る（元のセッションの worktree のブランチは古いまま残る）
- #115 の上に積んだ #117 は、#115 の squash マージの後に `git rebase --onto origin/develop/1.0.0 <載せ直した #115 のコミット>` で、睡眠のコミットだけを載せ直した。#115 のマージ前に同じ形で解いて試しておくと、マージ後は移して push するだけで済む
- 新しい worktree で Flutter のテストやビルドをすると、`.gitignore` の `assets/.env` が無いので asset の取り込みで止まる。テストは中身を読まないので、空のファイルを置けば通る（本物はコピーしない）
- 新しい worktree で `pub get` すると、`pubspec.lock` の `meta` と `test_api` が下がる（Flutter 3.41.9 との既存のずれ）。コミットに入れない

### cron 失敗の監視が初めて知らせたのは、関数に届く前の 503 だった
- 11/16 03:00 の `auto-skip-workouts` が `HTTP 503`（`upstream connect error or disconnect/reset before headers`）で失敗した
- 関数の中で記録する案（設計書 §3 で採らなかった案）では残らない種類の失敗で、HTTP の応答をそのまま読む今の作りだから見つかった

## 記録ストリーク表示（フェーズ10.3、2026-11-23）で得た知見

### 「自分で付けた記録」は source と、睡眠の評価で見分ける
- 体重の `source` は `manual` / `message` / `healthkit`（Android の Health Connect も `healthkit`）。食事・運動は `manual` / `message` だけ。睡眠は `manual` / `healthkit`
- 目覚めの評価は、その日にヘルスケアの睡眠の行があると評価だけを書き足し、`source` は `healthkit` のまま。`source` だけで判定すると評価が数えられないので、`wakeup_rating` があれば数える
- ワークアウトの完了は `workout_assignments` の `status = 'completed'`・`finished_at` と、`workout_plans.plan_type`（`self_guided` / `session`）で見る。アプリで完了すると `#運動:完了` のタグ付きメッセージも送るので、`exercise_records`（`source = message`）もできる（設計の初版は「できない」と書き、レビューで直した。コードの流れを最後まで追ってから前提を書く）
- `manual` / `message` の記録は本人のものだけ（Web は記録の表に書かない。`parse-message-tags` は顧客が送ったメッセージだけを記録にする）

### 日付で数える SQL は、セッションの時間帯を変えてテストする
- テストの各確認を、セッションの時間帯 UTC・Asia/Tokyo・UTC+14・UTC-12 で回すと、`current_date` やセッションの時間帯で切る `::date` の誤りが、テストを回す時刻によらず見つかる
- 連続は「新しい順の n 番目の日 = 今日 - n」で数える。日付どうしの引き算は ±infinity で例外になるので、この向きで書く（本人が書ける列に infinity が入っても関数が落ちない）

### SECURITY INVOKER の関数でも anon の REVOKE が要る
- 記録の表の顧客用 SELECT ポリシーは TO の指定が無く、anon にも効く。関数の EXECUTE が anon に残ると、本人のクレームを持った anon で読めてしまう
- Supabase の既定権限で、新しい関数には anon にも EXECUTE が付く。`REVOKE ALL ... FROM PUBLIC, anon` を明示する

### ホームの情報は、ホームに戻るたびに読み直される
- メイン画面は表示中のタブだけを作る（`_screens[_currentIndex]`）ので、ホームで読む自動破棄の provider は、ホームに戻るたびに作り直される。ほかのタブでの記録の変更ごとに invalidate を足さなくてよい
- 足すのは、ホームを離れずに変わる場面だけ（前面に戻ったとき・ホームの中の操作のあと）

### 先取りの表示は短い時間だけにする
- 「送ったタグから今日は記録済みとみなす」先取りを1日じゅう効かせると、記録にならなかったタグ（全角の数字・範囲外の値）やタグを消す編集のあとも「今日も記録しました」と出続け、本人が記録しないまま連続が切れる。webhook の遅れを埋めるだけなら 60 秒で足りる（レビューで直した）
- 日付はサーバーの送信時刻（`messages.created_at`）で決める。記録の `recorded_at` も同じ時刻なので、0 時の前後で端末の時計とずれても記録と同じ日になる

### QA で記録を作るときの注意
- この版のアプリには、体重・食事・運動を手で追加・削除する画面が無い（記録はメッセージから）。昨日の日付の記録は画面から作れないので、「昨日まで続いている」状態は翌日に確かめる
- テスト用クライアントの目標体重は 60.0kg。`#体重 60` を送ると、ホームの目標カードが「目標の 60.0 kg に届きました」になる（画面側の判定。DB の goal_achieved_at は付かない）。目標と違う値で試す
- iOS シミュレータでも、メッセージのタグのボタン（体重・食事・運動）から数値の欄に入れれば、全角にならずに `#体重 60kg` を送れる

## 割り当ての書き込みガード（フェーズ5.11、2026-11-23）で得た知見

### 報告されたポリシーだけでなく、同じ表の全ポリシーを読む
- 報告は「顧客の UPDATE ポリシーに列の制限が無い」だったが、同じ表のトレーナー用 ALL ポリシー（`WITH CHECK (trainer_id = auth.uid())`）が `client_id` を縛っておらず、トレーナーが authenticated で他トレーナーの顧客に割り当てを INSERT できた（顧客のアプリに出て、そのトレーナーのプランも読ませられ、完了にすると顧客の記録の連続にも数えられる。担当トレーナーには見えない）
- 役割（顧客・トレーナー・anon）× 操作（INSERT / UPDATE / DELETE）× 表（親・子）で表にしてから設計する。正規の経路が無い組み合わせ（ここでは authenticated の INSERT / DELETE）は、GRANT とトリガーの両方で閉じる

### 別の表を引く判定をポリシーに入れると RLS が再帰する — トリガーで判定する
- `workout_plans` の `clients_read_assigned_plans` が `workout_assignments` を参照しているので、`workout_assignments` のポリシーに `plan_id IN (SELECT id FROM workout_plans WHERE plan_type = 'self_guided')` を足すと、顧客・トレーナーとも UPDATE が 42P17 `infinite recursion detected in policy`（RESTRICTIVE でも同じ。隔離スタックで確認）
- BEFORE トリガー（SECURITY INVOKER）の中の SELECT は普通のクエリなので再帰しない。呼び出し元の RLS で読み、見えなければ拒否（fail closed）にする。テストでは、参照先のポリシーを SAVEPOINT の中で外すと正規の書き込みも拒否されることまで確かめ、ガードがそのポリシーに頼っていることを固定した

### FK の参照動作は「参照側の表の所有者」として動く
- Web の `deleteSession.ts` はブラウザのクライアント（authenticated のトレーナー）で `sessions` を消す。そのときの `workout_assignments.session_id` の ON DELETE SET NULL は `workout_assignments` の所有者（postgres）として実行され、ガードの `current_user` は postgres になるので、`current_user NOT IN ('authenticated', 'anon')` の素通しで止まらない（SQL テストと API リプレイで確認。プラン・顧客の削除の CASCADE も同じ）
- 書き込み経路の全数調査は、対象の表を書くコードの grep だけでは足りない。親の表の DELETE / UPDATE が **FK の参照動作で対象の表を書く**経路も、誰のロールの操作かと一緒に洗い出す

### BEFORE ROW トリガーで DELETE を素通しにするときは OLD を返す
- INSERT / UPDATE / DELETE を1つの関数で扱い、素通しの分岐で `RETURN NEW` とだけ書くと、DELETE では NEW が NULL なので**削除が黙って取り消される**（エラーにならない）。負の対照で、service_role の DELETE が 0 行になった。素通しの分岐にも `IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;` を書き、テストで DELETE の行数と CASCADE を確かめる

### 列 GRANT のある表で「トリガー層だけ」を試すときは SAVEPOINT で戻す
- 表単位の REVOKE は同じ権限の列単位の GRANT もまとめて剥がす（隔離スタックで、表の UPDATE を GRANT → REVOKE すると、authenticated の UPDATE 列権限が 6 → 0 になった）。テストで一時的に表の権限を戻すときは `SAVEPOINT` → `GRANT` → 確認 → `ROLLBACK TO SAVEPOINT` で元の最終形に戻す。拒否のあとの行の不変は、戻す前に postgres で全行の `to_jsonb` のスナップショットと比べる

### API リプレイの判別力は、修正前の状態に戻して確かめる
- migration ヘッダーに書いた「緊急時の戻し方」の (3)（全部戻す）の SQL を隔離スタックに当てると、relacl が修正前と同じに戻り、同じ API リプレイの 44 ケースのうち 25 ケースが落ちた（顧客の不正な PATCH が 204 で行を変える・他トレーナーの顧客宛ての POST が 201 など）。リプレイが不正な変種を見分けていることと、戻し方の SQL が正しいことを一度に確かめられる。そのあと、データの入った修正前の DB に migration を流し直し（本番と同じ条件）、44/44 に戻ることも確かめた
- ユーザーの JWT は `supabase status -o env` の `JWT_SECRET` で HS256 署名して作れる（CLI 2.120・PostgREST v12.2.3。GoTrue にユーザーを作ってログインしなくてよい）。値は環境変数で渡し、画面にもファイルにも出さない

### 「完了」にしたセキュリティ修正が本番に出ているかは、本番のデプロイ元で確かめる
- DB の変更は `db push` ですぐ本番に効くが、Web の変更は main へのリリースまで本番に出ない（Vercel の本番は main）。5.5（API Route の認証）は 2026-07 に完了扱いだったが、本番 Web は 2026-04-26 の main のままで、route.ts 24 本のうち 20 本が認証なしで supabaseAdmin を使っていた（5.11 のレビューで発見 → 5.12）
- DB 側のガードの評価・レビューでは、develop ではなく**本番で動いているアプリの版**の書き込み経路を前提にする。5.11 のガードは DB に直接届く経路（PostgREST に authenticated / anon で届く要求）だけを塞ぎ、本番 Web の未認証の API（service_role）からの同じ書き込みは止められない

### 権限の確認は `has_*_privilege` で書く — `information_schema` は見る人によって行が減る
- `information_schema.column_privileges` / `table_privileges` は、見る人が grantor か grantee（またはその所属）の権限しか出さない。5.11 の適用後に Supabase MCP の `execute_sql`（`supabase_read_only_user`）で確かめると、実際は9列ある authenticated の UPDATE が0件と出た。migration ヘッダーの「適用後の確認」で余分な列権限を探す部分は、このユーザーでは余分な権限があっても0行になる（隔離スタックでは postgres で流したので気づかなかった。SQL エディタも postgres なので見える）
- 権限の確認は `has_table_privilege` / `has_column_privilege` / `has_any_column_privilege` / `has_function_privilege` と `pg_attribute` で書く。見る人に関係なく、そのロールの実際の権限（PUBLIC やロールの所属を通した付与も含む）を返す。migration 末尾の検査 DO ブロックはこの形だったので、適用時の検査は正しく効いていた
- 「0 行なら OK」の確認には、見えていることの対照を一緒に出す（ここでは、付けたはずの9列を `has_column_privilege` で数えて 9 になること。改ざんの確認では全行数）。0 行が「無い」のか「見えない」のかを分けられる

## Health Connect の権限画面からプライバシーポリシーを開く（フェーズ1.6 の残り、2026-11-23、`fix/health-connect-privacy-policy`）で得た知見

### 「プライバシーポリシー」の入り口は2つ — 専用の Activity に向け、Flutter は起動しない
- Android 13 以下（Health Connect が APK の端末）は `androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE` の intent-filter、14 以上は `VIEW_PERMISSION_USAGE` + `HEALTH_PERMISSIONS` の activity-alias（`START_VIEW_PERMISSION_USAGE` で守られる）から入る。health プラグインの README どおり MainActivity に向けると、リンクを押してもアプリが開くだけになる
- Android の公式の例と同じく、専用の Activity（`PermissionsRationaleActivity`）に向け、外部のブラウザでプライバシーポリシーを開いてすぐ閉じる。URL は Dart の `LegalLinks.privacyUrl` と Kotlin の2か所に持つので、Dart のテストで Kotlin のソースを読んで照合する

### adb での再現: 13 以下の入り口は名指し（`-n`）で開く
- intent-filter に `DEFAULT` の category が無い（公式の例も、変更前の MainActivity も同じ）ので、`am start -a androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE -p <pkg>` は `unable to resolve Intent` になる。Health Connect は受け手を問い合わせてから名指しで開くので、`-n <pkg>/.PermissionsRationaleActivity` で再現する
- 14 以上の alias は adb から直接は開けない。Health Connect の権限の要求の画面の「privacy policy」か、アプリごとの権限の画面（`am start -a android.health.connect.action.MANAGE_HEALTH_PERMISSIONS --es android.intent.extra.PACKAGE_NAME <pkg>`）の「Read privacy policy」から押す
- 開いた URL は `logcat -s ActivityTaskManager:I` の `START u0 {act=android.intent.action.VIEW dat=https://<host>/...}` で確かめる（パスは伏せられるので、値はテストで照合する）。新しいエミュレータの Chrome は初回の案内が出て、進めると Chrome の利用規約に同意することになるので、ページの中身はそこでは見ない

### アプリのリンク先が本番で開けるかは、本番の Web で確かめる
- 規約の3ページ（6.1、2026-07）は develop にしか無く、本番の Web（main、2026-04-26）では `/privacy`・`/terms` が 404 だった。アプリの設定・同意ダイアログのリンクも、本番では開けていなかった
- アプリに外部のリンクを足す・変えるときは、`git ls-tree -r --name-only origin/main -- fit-connect/src/app` と本番の URL（公開ページの GET）で、リンク先が本番に出ているかを確かめる

### エミュレータのスナップショットにアプリが入っていないことがある
- `-no-snapshot-save` で起動していたため、Medium_Phone_API_37.0 の default_boot は前回の QA の前のままで、アプリも書き込み用アプリも入っていなかった。検証用ビルドを入れ、テストログインからやり直す（権限の最初の要求から確かめられる）

## このリポジトリは公開（2026-11-23 に確認）

### 本番でまだ塞がっていない穴の経路・手順は、ドキュメント・PR・コミットに書かない
- `hoshiyuu0320/fit-connect` は公開リポジトリで、タスク表・lessons・PR 本文・コミットメッセージは誰でも読める（`gh repo view hoshiyuu0320/fit-connect --json visibility`）
- 本番に残っている穴は「どの種類の問題か」と「直したかどうか」だけを書き、経路・手順・具体的な URL や id の手に入れ方はオーナーへの報告に書く。修正が本番に出た後なら、経緯として詳しく書いてよい
- セキュリティの記録を書く前に visibility を確かめる。サイドセッションのブリーフにも書く

## 本番 Web（main）への hotfix（フェーズ5.12、#124、2026-11-26）で得た知見

### 列を消す migration は、本番で動いている Web（main）がその列を使っていないかを確かめてから当てる
- 8.3①（2026-09）の migration `20260906000200` で `client_notes.session_number` を消したが、本番の Web（main）の API はこの列を書き続けていた。本番ではカルテの作成・編集が PostgREST の `PGRST204` で 500 になっていて、#124 の作業で見つかるまで気づかなかった
- migration は develop から `db push` で本番に当たるが、Web は main のまま（Vercel の本番は main）。列の削除・名前の変更の前に、`git grep -n <列名> origin/main -- fit-connect/src` で本番の Web が使っていないかを見る。使っていれば、main を先に直すか、列を残す

### 本番に出たかは、新旧で応答が変わる読み取りの要求で先に確かめる
- デプロイの成功は、GitHub の Deployments API（`deployments?environment=Production`）とコミットのステータスで確かめる。#124 のマージの直後は前の本番しか出ず、ステータスは pending だった
- そのあと最初に送るのは、古いコードと新しいコードで応答が変わり、どちらでもデータを返さず書き込まない要求にする（#124 では、存在しない trainerId での `GET /api/tickets/all`。古いコードなら 200、新しいコードなら 401）。新しいコードだと分かってから POST を送る。古いコードが動いていると、POST が本番に書き込むことがある

### main に hotfix を入れたら、develop へ戻す作業をタスクに残す
- main が develop に無いコミットを持つと、次に develop を main へ出すときに衝突する（#124 では7本）。hotfix の方が正しいファイル（#124 の `trainers/create`）は、衝突を develop の版で解くと壊れる
- hotfix の PR に、`git merge-tree` で試した衝突の一覧とファイルごとの解き方を書き、タスク表に develop へ戻すフォローアップを残す

## プランのフォームの空の数値欄（5.12 のフォローアップ、2026-11-28）で得た知見

### react-hook-form の `valueAsNumber` は、触っていない空欄も NaN にする — 任意の数値欄は `setValueAs` で空を undefined に
- RHF 7 は登録のとき、既定値が `undefined` なら入力欄（DOM）の値を読む。`valueAsNumber` だと空文字が `NaN` になるので、触っていない空欄も `NaN`。`z.number().optional()` は `NaN` を通さず、`handleSubmit` が検証で止まる。そのエラーを表示する欄が無いと、何も起きないように見える（フォーカスだけが空欄へ移る）
- 任意の数値欄は `setValueAs`（空・空白・`NaN` → `undefined`、数字の文字列 → number。RHF は既定値の number にも呼ぶので両方を受ける）にする。`valueAsNumber` とは併用できない
- `type="number"` の欄に `noValidate` の無いフォームでは、小数（step の既定は 1）はブラウザの検証が先に送信を止め、吹き出しが出る。zod の「整数で」のメッセージは、一度送信したあとの入力し直しで出る
- 編集の API が `if (x !== undefined) update.x = x` の形だと、フォームが空欄を `undefined` で送ると JSON から消え、編集で消した値が残る。空は `null` で送る
- 数値欄のあるフォームを直すときは、`valueAsNumber` の他の使いどころ（`git grep -n valueAsNumber fit-connect/src`）も見る

### 隔離スタックの Web の QA は、テスト用トレーナーを `NEXT_PUBLIC_DEV_LOGIN_*` に渡してテストログインのボタンで入る
- 隔離スタックに admin API でトレーナーを作り（メール確認済み・`trainers` の行も入れる）、そのメールとパスワードを dev server の環境変数 `NEXT_PUBLIC_DEV_LOGIN_EMAIL` / `NEXT_PUBLIC_DEV_LOGIN_PASSWORD` に渡すと、ログイン画面の「テストログイン」で入れる。合成 Cookie は要らない。値はスクリプトでファイルにだけ書き、画面にもログにも出さない
- 隔離スタックの cron は、postgres では `cron.job` を UPDATE できない（permission denied）。`select cron.alter_job(jobid, active := false) from cron.job where active` で止める
- 修正前の版の再現（負の対照）は、修正後のファイルをスクラッチに控え、`git show origin/develop/1.0.0:<path> > <path>` で戻して同じ dev server（HMR）で行い、控えから戻したら sha256 で一致を確かめる

## RLS の CI テスト基盤（フェーズ5.4、2026-11-28）で得た知見

### UPDATE・DELETE の穴は、列を読まない形で試す — `SET id = id` は SELECT のポリシーに隠される
- `UPDATE t SET id = id` は列を読むので、UPDATE のポリシーに加えて SELECT のポリシーも掛かる。他人に UPDATE を通すポリシー（`FOR UPDATE TO authenticated USING (true)`）を足して試すと、SELECT が絞っているせいで 0 行になり、穴を見逃した。`SET 列 = DEFAULT` / `SET 列 = NULL`（WHERE も RETURNING も無し）なら届いた
- 同じ値での上書きは `to_jsonb` の写しの比較では見分けられず、本当に消すと FK の参照エラーが穴を隠す。届いた行を BEFORE トリガーで記録して NULL を返す（行は変わらない）形にした（`rls_baseline_test.sql`）

### 権限（GRANT）で止まる穴は、振る舞いのテストでは見えない — ポリシーの静的な確認と両方で守る
- anon に表の権限が無い表（例: `payments`）に `FOR SELECT TO anon USING (true)` を足しても、権限の層で止まるので、振る舞いの確認は通る。あとで誰かが GRANT を足した瞬間に開く。条件の無いポリシーを許可リストで止める静的な確認を併せて置いた

### docker exec の外で `2>&1` すると、psql の NOTICE と stdout の順序が入れ替わる
- 最後の `PASSED` が NOTICE（stderr）で出るテストでは、外でまとめると後ろの行（完了タグ `DO` など）が先に届き、「最後の行が PASSED」の判定が揺れた。コンテナの中で `sh -c 'exec psql ... 2>&1'` とまとめ、`-q` で完了タグを消す（`run_all.sh`）
- Supabase CLI は DB のボリュームにもコンテナと同じ `supabase_db_<id>` という名前を付ける。コンテナの有無は `docker inspect --type container` で調べる

### CI の DB は `supabase db start` で足りる
- DB のコンテナだけが残り、`supabase/migrations` をすべて当てる（auth・storage の schema も、使い捨てのコンテナが作る）。手元で 15 秒ほど。seed は config の `[db.seed] enabled = false` で止める（`Seed.sql` は macOS では既定の `seed.sql` として読まれるが、Linux では読まれない。どちらでも同じになるよう明示する）

## スケジュールの罫線のずれ（#128、2026-11-28、`fix/calendar-grid-alignment`）で得た知見

### スクロールする本文と、外に置いた見出しを同じ grid で揃えると、スクロールバーの幅だけずれる
- 週表示は、曜日のヘッダーが `overflow-y-auto` の外、時間のグリッドが中にあった。スクロールバーが常に出る環境（マウスをつないだ Mac など）では、グリッドだけがその幅（15px）狭くなり、右の列ほど罫線がずれる。オーバーレイのスクロールバーでは幅が 0 なので、トラックパッドだけの Mac では再現しない
- 見出しを同じスクロール容器の中に入れて `sticky top-0` で固定すると、幅が必ず一致する（`scrollbar-gutter: stable` でも揃うが、Safari 18.2 より前は効かない）
- 内蔵ブラウザはスクロールバーが 15px 出るので再現できる。確認は目視ではなく、見出しのセルと罫線のセルの `getBoundingClientRect().right` を JS で比べる

### 並行するセッションが内蔵ブラウザで QA していると、ログインの Cookie が上書きされる
- 内蔵ブラウザの Cookie はポートで分かれない。隔離スタックはどれも `127.0.0.1` なので Cookie 名が `sb-127-auth-token` で同じになり、別のセッションがテストログインすると、こちらの API Route が 401 になる（Cookie の JWT の `iss` が別のポートになっている）
- `docker ps` に別の隔離スタックがあれば、ログインし直さない（相手の QA を壊す）。親の `.claude/launch.json` も並行セッションが構成を足すので、控えから丸ごと戻さず、自分の構成だけを取り除く

## trainers を読める行と列を役ごとに絞る（フェーズ5.13、2026-11-28）で得た知見

### 列単位の GRANT は `select *` を丸ごと 42501 にする — アプリが `*` で読む役は、行（RLS）で絞る
- 表の SELECT を外して列の SELECT だけを付けると、`*` や付けていない列を含む要求は、読める列だけを返すのではなく、要求ごと `permission denied`（42501）になる。PostgREST の `select=*`、supabase-js の `select('*')`、supabase_flutter の引数の無い `.select()` は、どれも `*`
- 5.13 では、Web の設定画面と Mobile の全部の版が `*` で読むので、ログイン後は行で絞り、ログイン前（Mobile の登録の3列だけ）は列で絞った
- 列で絞りたい役があるときは、先にアプリを列を指定して読む形にし、その版が行き渡ってから絞る（Mobile は、版を上げたビルドを配って強制アップデート）

### 権限を絞る migration は、最後に `has_*_privilege` で結果を確かめ、違えば例外で止める
- `REVOKE` は、migration を流す役が付けた権限しか外さない。本番に別の付与者の GRANT や PUBLIC への GRANT があると、黙って残る。`has_column_privilege`・`has_table_privilege` は、付与者・PUBLIC・役の継承を全部含めて判定する
- 5.13 では、DO ブロックで anon の列とテーブルの権限・ポリシーの組を確かめた。CLI はファイルごとに1つのトランザクションで当てるので、例外で migration ごと戻り、版も記録されない（隔離 DB で、別の付与者の GRANT を作って確かめた）
- 手で権限を戻すときの注意: `REVOKE SELECT ON TABLE` は、その役の列単位の SELECT も一緒に外す

### Realtime と GraphQL も、REST と同じ列の権限と RLS に従う — 確かめるときは3つとも
- Realtime の postgres_changes は、購読者の役の列の権限で通知の列を落とし、RLS で届ける行を選ぶ。pg_graphql は、その役が読めない列をスキーマから消す（`Unknown field`）。どれも隔離スタックで、当てる前と後を比べて確かめた
- 表を `supabase_realtime` に入れると、RLS と列の権限が許す範囲で、変更の通知が届く。読めてよい範囲を決めるときは、通知も含めて考える
- pg_graphql 1.6 は、スキーマのコメントで許さない限り、`__schema`・`__type` を返さない。列が見えるかは、列を1つずつ選んで確かめる

### Mobile の古い版が何を読むかは、git の歴史から洗い出す
- 端末に残る古いビルドも、同じ DB を読む。読み方を変えずに権限を絞るには、全部の版の読み方を知る必要がある。`git log -S"<表名>"` を、subtree の取り込み（2026-04-26）の前のパス（`lib/...`、その前は `fit_connect_mobile/lib/...`）でも引く
- pubspec の版は 1.0.0+1 のままなので、強制アップデート（`app_config.min_supported_version`）では古いビルドを選べない。古いビルドを切るには、先に版を上げたビルドを配る

### 公開のリポジトリで本番の穴を直す migration は、本番に当ててから PR を出す
- migration とテストは、直す前に何が誰にできたかを示してしまう。PR（ブランチの push）から本番に当てるまでの間、直し方から穴が分かる
- 5.13 では、隔離スタックでテストと当てる前後の比較を済ませ、オーナーの指示で手元のブランチから本番に `db push` してから、PR を出した。本番に当てた migration は版が記録されるので、あとで develop から `db push` しても流し直されない
- ワークツリーから本番に当てるときは、本番とリンク済みのチェックアウトの `supabase/.temp` を写す（gitignore 済み）。終わったら消す（誤って本番に流さないため）

## メッセージの送信の不具合（フェーズ8.9、2026-11-29）で得た知見

### 呼び出された側が失敗を握りつぶすと、呼び出した側は成功と思って下書きを消す
- 入力エリア（ChatInput）は `onSend` が投げたら下書きを残す作りだったが、渡した `onSend`（メッセージ画面）が例外を受け止めてスナックバーを出すだけだったので、失敗しても下書きが消えていた。失敗は投げ返し、知らせは1か所で出す
- 失敗の知らせに例外の文字列（`$e`）を出さない。詳しくは `debugPrint` に出す

### 送り直しの二重登録は、端末で決めた id と主キーの重複で防ぐ
- 時間切れ・通信断のとき、要求がサーバーに届いたかは端末では分からない。メッセージの id を端末で決め（下書きの中身が同じ間は同じ id）、送り直しが主キーの重複（23505 / `messages_pkey`）になったら、その行を読み直して送れた扱いにする
- DB 側は `messages.id` に端末の値をそのまま入れる。ガードが id に触らないことはテスト（`column_write_guards_test.sql` の f1b）で固定した。10.4 の送信待ちも同じ形で重複を防げる

### 送信中の印は、送信の全体にかける
- 写真があるときだけアップロード中の印を立てていたので、写真の無い送信は遅い回線で連打すると2通になった。写真のアップロードからメッセージの登録までを1つの「送信中」にする

### 失敗の知らせをスナックバーにすると、入力行と送信ボタンを覆う
- キーボードが開いていると、スナックバーはキーボードのすぐ上（＝入力行の位置）に出て、約4秒、送信ボタンを押せなくなる。すぐに失敗すると2つ並んで約8秒。知らせは入力エリアの中（入力行の上）に出し、時間では消さない

### 場面で包みの型が変わると、入力欄が作り直されてキーボードが閉じる
- 入力行を、会話ではキー無しの `Row`、記録フォームではキー付きの `Padding` で包んでいたので、フォームを開く・閉じるたびに Flutter が入力欄を作り直し、キーボードとの接続が切れていた。新しい入力欄が同じ `FocusNode` を付け直すので、フォーカスは残って見える（`debugDumpFocusTree` では気づけない。`EditableText` の State が同じかで確かめる）
- 場面で並びを変えるときも、入力欄を含む部分は同じ型・同じ `GlobalKey` の包みにする。テストは「開く前と後で `EditableTextState` が同じか」で書ける
- 作り直しを止めると、キーボードは開いたままになる。それで困る場面（記録フォームを開くと、フォームの上がキーボードに押し上げられて隠れる）では、フォーカスをはっきり外す。「たまたま閉じていた」動きに頼らない

### Mobile の QA で通信の失敗を作るには、隔離スタックのコンテナを止める
- 隔離スタックの kong を `docker stop`（すぐ失敗）・`docker pause`（応答なし）、写真は storage を止める。Mac のネットワークを切らずに済み、ほかの作業を止めない。`docker unpause` で、時間切れにした最初の要求があとから届く場合（送り直しの重複）も再現できる
- worktree の Mobile を隔離スタックに向けるときは、`assets/.env` を隔離スタックの URL と anon キーで書き（本物はコピーしない）、テストログインの値は scratch の json を `--dart-define-from-file` で渡す。ビルドすると gitignore 済みの `ios/Flutter/Generated.xcconfig` と `ios/Flutter/flutter_export_environment.sh` に DART_DEFINES（base64）が残るので、終わったら消す
- シミュレータの日本語 IME はスペースを変換に使うので、入力の文はスペースの無い ASCII にする

## 記録の日付の範囲（フェーズ8.10、2026-12-05）で得た知見

### ローカルの `DateTime` の `toIso8601String()` には時差が付かず、DB は UTC として読む
- Dart のローカルの `DateTime`（`DateTime.now()`・`DateTime(年, 月, 日)`）の `toIso8601String()` は `2026-12-05T00:00:00.000` のように時差が付かない。PostgREST に渡すと `timestamptz` は UTC として読むので、日本時間の端末では範囲の境目が 9:00 になる（今日の食事に 9 時前の朝食が出ない・今週が月曜の 9:00 から始まる）。フェーズ8.5 の Web のレポート（「timestamptz を素の日付（'yyyy-MM-dd'）で `.lte` すると終了日がほぼ丸ごと漏れる」）と同じ原因
- `timestamptz` の列の絞り込みと書き込みは `toUtc().toIso8601String()`（末尾が `Z`）で送る。境目は端末のローカルの 0:00 で決めて、UTC に直して比べる
- 次の日・次の週の始まりは `DateTime(年, 月, 日 + 1)` のように暦で作り、半開区間 `[始まり, 次の始まり)` で比べる（`add(Duration(days: 1))` は夏時間のある地域で1時間ずれる）
- この不具合は 2026-10-04 の再デザインのとき Mobile のタスク表の「別タスクの候補」に書かれていたが、横断のタスク表に無かったので2か月残った。数がずれて見える（データが誤って見える）候補は、横断のタスク表（フェーズ8）にも載せる

### repository のテストは送る値を確かめ、QA のデータは境目の前後に置く
- 偽の REST サーバー（`FakeSupabaseRestServer`）は範囲を見ないので、返った件数だけを確かめるテストでは時差の誤りを見逃す。送った `recorded_at` の値（末尾が `Z`・境目の時刻）を確かめる
- 日中の記録だけでは QA で気づけない。前日の 23:30・今日の 7:30・月曜の 7:00・1日の 7:00 のように境目のすぐ前後に記録を置き、直す前のコードに戻して同じデータでずれが出ることも確かめる（負の対照）

## 運動のタブの二重（フェーズ8.11、2026-12-05）で得た知見

### 1つの出来事が2か所に書かれると、両方を並べる画面で二重になる
- プランの完了では、アプリが割り当てを completed にし、完了報告のメッセージからサーバーの関数（`parse-message-tags`）が運動の記録も作る。運動のタブは両方を並べていたので、同じ1回が2件になった。画面に何を並べるかを決めるときは、アプリのコードだけでなく、トリガーと Edge Function も含めて、その出来事が書かれる先をすべてたどる
- 片方を除くときは、元のメッセージ（タグと本文の先頭の決まった文）で見分ける。メモ・種類・タグだけで決めると、手で送った運動の記録（例:「#運動:筋トレ スクワット完了」にも `#運動:完了` のタグが付く）まで消える
- 残す側の行が消えたときの見え方も決めておく。プランを消すと割り当てが CASCADE で消え、残った運動の記録は除かれたままなので、その完了は運動のタブから見えなくなる

### 本物のサーバーの関数を通す QA は、過去のデータを先に入れてから Vault を設定する
- 過去のデータ（メッセージと、関数が作るはずの記録）は postgres で先に入れ、そのあと隔離スタックの Vault に送信先を入れる。Vault が空のうちはトリガーが警告を出すだけで関数を呼ばないので、過去のデータから記録が二重に作られない。今日の分はアプリで完了し、サーバーの関数が記録を作る本物の経路で確かめる（Vault の入れ方は「ローカルで secret キー認証の Edge Function を通す方法（CLI v2.75）」）
- 直す前のコードに戻して、同じデータで二重になることも確かめる（負の対照）。運動のタブは引っ張って読み込み直せないので、期間を切り替えて読み込ませる

## Web の運動タブの完了の二重（フェーズ8.12、2026-12-06）で得た知見

### 2つの出どころを合わせて重複を除くときは、それぞれの読み込む範囲をそろえて考える
- Web の運動タブは、割り当てを直近30日（`getClientAssignments`）、運動の記録を日付によらず最新100件読む。Mobile（8.11）のように完了報告から作られた記録を常に除くと、30日より前の月とプランを消した日は、残す側（割り当て）が読み込まれていないので、その完了がタブから消える
- 除くのは、残す側が同じ画面に読み込まれているときだけにする。8.12 では、同じ日（`assigned_date` か `finished_at` の日）のプランがあるときだけ除いた。どちらかの読み込む範囲を変えたら、除く条件も見直す

### supabase-js の select に、列の文字列を和の型の変数で渡すと、行の型を解析できない
- `const columns = flag ? '*, source_message:messages(tags, content)' : '*'` を `.select(columns)` に渡すと、行の型が `ParserError<"Unexpected input: …">` になり、tsc が通らない（supabase-js 2.49.8）。`.select<string, Row>(columns, { count: 'exact' })` と行の型を明示する

### Web の QA で顧客の書き込み（プランの完了・メッセージ）が要るときは、顧客のテストユーザーのトークンで REST から書く
- Web には顧客の画面が無い。隔離スタックの顧客のテストユーザーで `/auth/v1/token?grant_type=password` からトークンを取り、アプリと同じ書き込み（`workout_assignments` の PATCH・`messages` の POST）を REST で送ると、トリガー → pg_net → Edge Function の本物の経路で記録が作られる（Vault の入れ方は「ローカルで secret キー認証の Edge Function を通す方法（CLI v2.75）」。過去のデータを先に入れてから Vault を入れる）。パスワードとトークンは表示せず、スクラッチのファイルは終わったら消す

## 記録タブからの直接記録（フェーズ10.2、2026-12-06）で得た知見

### ボトムシートの入力は、外を押す・ドラッグでキーボードを閉じられるようにする
- iOS の数字のキーボード（decimal / number pad）には「完了」キーが無い。`textInputAction` を付けても出ない。シートの中身を `GestureDetector`（空いたところを押すと unfocus、読み上げには出さない）で包み、スクロールに `keyboardDismissBehavior: onDrag` を付ける
- 単体テストでは気づけない（テストのキーボードは閉じる手段を問わない）。数字の欄があるシートは、実機かシミュレータで「キーボードを閉じてから主ボタンを押す」まで通す

### 通知から画面を開くときは、上に残った画面と、開くまでの間に来た次の要求を見分ける
- popUntil で閉じられない画面（入力の途中のシート・同意のダイアログ）が残ったら、重ねて開かない。フレームのあとで開くときは、その間に次の要求や別の画面が来ていないか確かめる（最後の要求だけ実行）
- 親が子のタブの位置を「再ビルドせずに持つ」とき、子は前の widget の値ではなく、最後に知らせた位置と比べて移る（同じ位置を続けて求められても移るように）

### iOS シミュレータで通知から開く確認は、通知を右へスワイプしてから「開く」を押す
- 通知センターの履歴で、通知の本体を押して出た「開く」は押しても反応しないことがあった。通知を右へスワイプして出した「開く」は効く。アプリを終了してから開く（コールドスタート）確認も同じ手順でできる

## 記録の表の書き込みのガード（フェーズ5.14、2026-12-06）で得た知見

### 日時の範囲のガードは、書き込みの経路が付ける時刻に合わせて決める
- ヘルスケアの体重は、その日の記録に 23:59 を付けるアプリがある（2026-04-18 の「バグ④」）。上限を「今 + 10 分」にすると、朝の同期でその日の体重が入らない。上限はアプリがヘルスケアから読む範囲の終わり（今 + 1 日）にそろえ、取り込みの行（`source = 'healthkit'`）にだけ当てた
- 時差の無い日時の文字列（Dart のローカルの `DateTime` の `toIso8601String()`）は、DB が UTC として読むので、日本時間の「今」が 9 時間先になって拒まれる。日時の範囲のガードは、書き込みの経路の日時を UTC にそろえてから（8.10 を先に）入れる
- 下限は、取り込みが読み直す範囲（30 日）に余裕を足して 31 日にした。範囲を決めるときは、ストアに残る古い版が読む範囲も確かめる

### 既存の行を整える migration は、当てる前に本番で対象の行を数える
- 5.14 の migration の「既存の行の整理」（元のメッセージの参照をそろえる）は、当てる前に同じ条件で本番の行を読み取りで数えた（0 件）。0 件でなければ、行を見てから当てるかを決める
- 行を書き換えるときは `set_updated_at` を止めて `updated_at` を動かさない（毎朝の検知〈`client_activity_snapshot`〉が、体重・睡眠の `updated_at` を同期の痕跡に使う）

## パスワード再設定（#164、2026-12-15）で得た知見

### PKCE のクライアントで送った再設定メールは、ほかの端末・アプリで開けない
- Web の `createBrowserClient`（@supabase/ssr）と `supabase_flutter` の既定は PKCE。`resetPasswordForEmail` を本体のクライアントで呼ぶと、リンクは `?code=` 付きになり、code_verifier を持つ要求した側（同じブラウザ・同じアプリ）でしか交換できない。アプリから要求したリンクを Web で開く、PC で要求したリンクをスマホで開く、のどちらも失敗する
- 再設定メールの要求だけ implicit フローの使い捨てクライアント（JS: `createClient(..., { auth: { flowType: 'implicit', persistSession: false } })`、Dart: `GoTrueClient(flowType: AuthFlowType.implicit)`）で送ると、リンクは `#access_token=...&type=recovery` になり、どこで開いても使える
- PKCE のブラウザクライアントは implicit のフラグメントを自動では取り込まない（"Not a valid PKCE flow url"）。ページでフラグメントを読んで `setSession` し、`history.replaceState` で URL からトークンを消す

### ヘッドレス Chrome の `--virtual-time-budget` では supabase-js の認証の待ちが進まないことがある
- `getSession` を待つページが「確認しています...」のまま止まった。実時間で動かす（CDP で開いて数秒待つ）と正しく進んだ。仮想時間で止まったら、まず実時間で確かめる

## 推定失敗のトーストが消えない（#168、2026-12-15）で得た知見

### action 付きの SnackBar は既定で消えない（Flutter 3.41）
- `SnackBar` は `persist = persist ?? action != null`。`SnackBarAction` を付けると `duration` が過ぎても閉じず、action か閉じるボタンを押すまで残る
- 時間で消したい action 付きの SnackBar は `persist: false` と `duration` を明示する。続けて出しうるものは `hideCurrentSnackBar()` してから出し、古いものを溜めない
- action のない SnackBar（`showRecordToast` 等）はこの影響を受けない

## 予約グリッドの Studio UI（#148、2026-12-18）で得た知見

### migration を当てていない新しい API を使う画面は、fetch をモックした一時ページで描画して確かめる
- 新しい列・表に依存する画面を本物の Supabase につなぐと、未適用の migration で API が失敗し、本番のデータにも書いてしまう。`src/app/<一時ページ>` で `window.fetch` を差し替えて部品だけを描画し、ダミーの `NEXT_PUBLIC_SUPABASE_*` で `next dev` を起動した（middleware の `getUser` は失敗しても描画は進む）。一時ページはコミットしない
- ドラッグの操作は、Chrome を `--remote-debugging-port` で起動し、CDP の `Input.dispatchMouseEvent` で本物のマウスの入力を送ると確かめられる（合成の PointerEvent では `setPointerCapture` が通らないことがある）。Node 24 の組み込み WebSocket で足りる

### worktree で node_modules を本体の symlink にすると、next lint がプラグインを見つけられない
- pnpm は eslint のプラグインを持ち上げないので、symlink 先から解決できない。`NODE_PATH=$PWD/node_modules/.pnpm/node_modules next lint` で動く
