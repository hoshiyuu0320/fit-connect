# Mobile オフライン Outbox — PR1（キューと記録のシート。フェーズ10.4）Implementation Plan

> **For agentic workers:** コントローラー（マネージャー）がタスクごとにサブエージェントへ渡す。担当のタスクの「完了条件」をすべて満たしてから報告する。ほかのタスクの範囲には手を出さない（要るものが足りなければ報告に書く）。

**Goal:** 記録のシート（体重・食事・運動の作成・編集・削除）で付けた記録を、まず端末のキューに書いてから送る。5秒以内に届けば今までどおり。届かなければシートを閉じて「送信待ち」にし、アプリが前面にある間に送り直す。送信待ちと送れなかったものは記録のタブに出し、送れなかったものは直すか消せる。

**Architecture:**
- キューはアカウントごとの JSON ファイル（`<application support>/outbox/<uid>.json`）。食事の写真は、キューに入れるときに端末へコピーする（`outbox/<uid>/photos/<photoId>.jpg`）。上げる先は `<uid>/<photoId>.jpg`（今と同じ形。キューに入れるときに決まり、送り直しても変わらない）
- 項目の状態は「待ち（pending）」「送信中（sending）」「送れなかった（failed）」。届いたら項目を消す
- 送る係（`OutboxSender`、keepAlive）は1つで、同時に1回だけ動く。記録の書き込みは今の repository の作成・更新・削除（10.2 の `record_write.dart`。端末で決めた id・23505 の読み直し・削除の0行は成功）をそのまま使う
- シートは `RecordWriteService`（10.2）を呼ぶまま。service が「キューに書く → この項目を先に送ってみる → 5秒だけ待つ」を行い、「届いた」「送信待ち」を返す（拒否はこれまでどおり例外で、シートの中に出す）
- 記録のタブは、キューの状態（`outboxQueueProvider`）を読んで、送信待ちの行・ラベル・件数を重ねる。グラフ・集計・ホーム・記録の連続は届いてから（D4）
- 「トレーナーにも送る」とチャットは PR1 では変えない（PR2）。DB・サーバーの変更は無い

**Tech Stack:** Flutter 3.41.9（fvm）・Riverpod（コード生成）・supabase_flutter・path_provider（依存にある。今は未使用）・uuid

**Spec:** `docs/superpowers/specs/2026-12-06-offline-outbox-design.md`（D1〜D8 はすべて A。§8 の前提もそのまま）

## Global Constraints

- 返答・コメント・UI の文言・報告は日本語。UI の文言は下の「文言」の表の文字列をそのまま使う
- Mobile は `fit-connect-mobile/` で `fvm flutter ...`。コード生成は `fvm dart run build_runner build --delete-conflicting-outputs`。テストは `fvm flutter test <ファイル>`、最後に `fvm flutter test` の全体と `fvm flutter analyze`
- `pubspec.lock` の変更（`pub get` が `meta`・`test_api` を SDK に合わせて下げる）は戻さなくてよいが、コミットしない
- `.env*`・`dev_login.json` を開かない・表示しない・コピーしない（`assets/.env` はテスト用のダミーが置いてある）
- 本番の Supabase に読み書きしない。migration・Edge Function は作らない・変えない
- 依存パッケージを足さない（`fake_async` なども足さない。時間はタイマーを作る関数・今の時刻を返す関数を注入して試す）
- UI は FIT-CONNECT Design System（`AppColors.of(context)`・`AppTextStyles`・`AppSpacing`・`AppRadius`・`AppSizes`・`shared/widgets/fc/`）。静的な色の定数・数値の直書き・絵文字を使わない。アイコンは Lucide
- 新しく作った・見た目を変えた Widget には、`fit-connect-mobile/CLAUDE.md` の形のプレビュー関数
- 規約は `fit-connect-mobile/.claude/agents/riverpod.md`（provider）・`flutter-ui.md`（画面）を読んで従う
- 作業は worktree `/Users/hoshidayuya/Documents/FIT-CONNECT/feature-offline-outbox`（ブランチ `feature/offline-outbox`）だけで行う。ほかの worktree を触らない。素の `git stash` を使わない
- 実装者はコミット・push をしない（コントローラーがタスクごとに確かめてコミットする）。サブエージェントを起動しない
- 同時に別のタスクが同じ worktree で動いていることがある。自分のタスクのファイル以外を書き換えない・戻さない。`build_runner` の生成物の差分が自分の変更と無関係なら、それには触れない

## Review Focus

1. 二重にならない: 同じ項目を何度送っても、記録は1件・写真は増えない（端末で決めた記録の id・23505 の読み直し・写真のパスはキューに入れるときに決める・すでに上がっている写真は成功）
2. 消えない: シートで「記録する」を押したら、送る前に端末のファイルに書く。アプリが途中で終わっても、次の起動で「送信中」は「待ち」に戻って送られる。送れなかったものは黙って捨てない
3. 日時（D3）: 作成で「今」のときは、1回目は日時を送らず、2回目からは押した時刻（UTC、末尾 `Z`）を送る。日時を選んだときは選んだ日時
4. 結果の分け方（§4.2）: 通信の失敗・時間切れ・5xx・トークンの更新の失敗はもう一度。42501・23514 などの4xx・行が無い（PGRST116）は送れなかった
5. まとめ方（§4.3）と順番（同じ記録の前の項目が残っていれば後ろは送らない。送信中の項目にはまとめない）
6. 5秒: 届いた・拒否はシートの中で今までどおり。通信の失敗はすぐ、返事が無ければ5秒でシートを閉じて「送信待ち」。閉じても送信は続く
7. アカウント: ログインしているアカウントの項目だけを送る。手動のログアウト・アカウントの削除で消す。自動のサインアウトでは残す
8. 前面だけ: 間隔のタイマーは前面にいる間だけ。前面に戻ったら間隔を最初に戻して送ってみる
9. 文字の大きさ 2.0・幅 320・ダーク・タップ領域 44 以上・読み上げのラベル（送信待ちのラベルを含む）

## 計画上の判断（設計書に明記の無い点）

1. **写真の上げる先**: 写真ごとに、キューに入れるときに `photoId`（UUID v4）を決め、端末のコピーは `outbox/<uid>/photos/<photoId>.jpg`、上げる先は `<uid>/<photoId>.jpg`。設計書 §4.5 の「項目の id から決める」を改めた（項目をまとめても名前がぶつからない。設計書も直した）
2. **すでに上がっている写真**: 同じパスへの2回目のアップロードがストレージの重複（409）で落ちたら成功として扱う
3. **シートの中の拒否**: 5秒以内に「送れなかった」になったら、シートの中に今までどおり出す（入力は残す）。その項目が今回新しく足したものなら、キューから消す（10.2 と同じく、閉じれば何も残らない）。既にあった項目（送信待ちの記録の編集など）にまとめたものなら、「送れませんでした」として残す
4. **端末に書けなかったとき**（ファイルの失敗）: 送らずに、シートの中に「端末に保存できませんでした。もう一度お試しください。」
5. **送信待ちの作成の行**: 押すと同じシートで編集（題名「〜の記録を編集」・主ボタン「保存」・「この記録を削除」）。保存は項目にまとめる。削除は項目ごと消す（サーバーには何も送らない）
6. **送信待ちの編集の行**: 行は、送信待ちの値を重ねて出す（グラフ・集計は届いてから）。押すと、重ねた値でシートが開き、保存は項目にまとめる
7. **削除を送信待ちの行**: 押せない（ラベルだけ）
8. **送れなかった行**: 押すとダイアログ（理由・「直して送る」・「消す」・「閉じる」）。削除の項目は「直して送る」の代わりに「もう一度送る」。理由が「記録が見つからない」なら「直して送る」は出さない。「直して送る」は同じシートを開き、保存で項目にまとめて「待ち」に戻す
9. **件数**: 記録のタブ（体重・食事・運動）ごとに、その種類の項目だけを数える。送信中は送信待ちに数える
10. **送る順番**: 古い順（キューの並び = 足した順。`queuedAt` で並べ替えない。端末の時計が戻ると同じ記録の作成と編集の順が逆になるため）。シートから足した項目は、同じ記録の前の項目が無ければ先に試す。もう一度（通信の失敗など）になったら、その回の残りはやめて間隔のタイマーに任せる。送れなかった項目は飛ばして次へ
11. **分からない失敗**: もう一度として扱う（ログに出す）
12. **届いたあと**: 黙って一覧を読み直す（トーストは出さない）。届いた行と送信待ちの行は id が同じなので、届いた行があれば送信待ちの行は出さない
13. **「今すぐ送る」**: 間隔を最初に戻して送ってみる。終わってもその種類の送信待ちが残っていれば、トースト「まだ送れていません。つながったら送ります」
14. **手動のログアウト**: `AuthNotifier.signOut()`（設定のログアウト・読み込み失敗の画面のログアウト・アカウントの削除の中）で、そのアカウントのキューと写真のコピーを消す。確認のダイアログの文言は、未送信（待ち・送信中・送れなかった）があるときだけ変える。残ったセッションのサインアウト（`_signOutStaleSessionIfNeeded`）・期限切れでは消さない
15. **ストレージから消してみる写真**: キューが上げた写真（端末のコピーから上げたもの）だけ。取り消し・まとめで使わなくなったときに、待たずに消してみる（つながっていなければ残る）。届いた記録から外した写真（`deleteOnSuccess`）は届いたあとに消す。「AI で推定」に使った写真（`<uid>/ai/…`）は消さない（サーバーの定期の掃除に任せる）
16. **リマインダー**: 送信待ち（待ち・送信中）の作成で、日時（選んだ日時、無ければ押した時刻）が今日（日本時間）のものは記録済みとして扱う。送れなかったものは数えない
17. **5秒**: `recordQueueWait = Duration(seconds: 5)`。写真があっても同じ（QA で見て変えてよい）
18. **届いたかもしれない作成の取り消し**（Task 2 で決めた）: 待ちで `attempts` が1以上、送れなかったで2以上の作成に削除が来たら、消し合わずに削除に置き換える（サーバーに行が残らないように）。外した写真の上げる先も、その項目が届いてから消す（`deleteOnSuccess`）
19. **アカウントの確かめ**（Task 2 で分かった）: トークンの更新が拒まれるとセッションが消え、例外にならずに anon のキーで送られる（42501・PGRST116・削除の0行になる）。送る係は1回ごとに、送る前と送ったあとに、ログイン中の uid が項目の uid と同じか確かめ、違えば結果を使わずにもう一度（auth）にして、その回をやめる
20. **届いていたかもしれない作成**（Task 2 で分かった）: 作成で `attempts` が2以上（`markSending` のあと）のときは、23505 の読み直しで前の試行の行が返り、あとでまとめた編集が当たらない。INSERT のあとに `values`（`recordedAt` があれば `recorded_at`、`photos` があれば `images` も）を UPDATE してから届いたとし、そのあとで `deleteOnSuccess` を消す
21. **もう一度の続け方**: 通信の失敗・時間切れ・auth はその回をやめる（ほかの項目も同じく通らないため）。server・unknown は、その項目を待ちに戻して次の項目へ進む（1つの項目が後ろを止め続けないように）
22. **送る前に分かる誤り**（`ArgumentError`）: 送れなかった（invalid）

## UI の指針（10.2 の指針に足すもの）

- ステータスは色だけで伝えない（文字で「送信待ち」などと出す。アイコンを添えるなら Lucide の `clock`・`alertCircle`）
- 送信待ちの件数は `FcInlineNotice.info`（操作「今すぐ送る」）、送れなかった件数は `FcInlineNotice.warning`。タブの「〜を記録」のボタンのすぐ上に置く
- 送れなかったときのダイアログは設定のログアウトの確認と同じ形（`AlertDialog`）。「消す」は error の色の文字
- 読み上げ: 行の読み上げの最後にラベルを足す（例「12月5日（金）7:30、61.1 kg。送信待ち。編集する」）

## 文言（一字一句このまま）

| 場所 | 文言 |
|---|---|
| シートで送信待ちにしたとき（トースト） | 作成「送信待ちにしました。つながったら送ります」／編集「変更を送信待ちにしました。つながったら送ります」／削除「削除を送信待ちにしました。つながったら送ります」 |
| 端末に書けなかったとき（シートの中） | 「端末に保存できませんでした。もう一度お試しください。」 |
| 記録のタブの上（送信待ち） | 「送信待ち N 件」・操作「今すぐ送る」 |
| 記録のタブの上（送れなかった） | 「送れなかった記録が N 件あります」 |
| 「今すぐ送る」のあとも残ったとき（トースト） | 「まだ送れていません。つながったら送ります」 |
| 行のラベル | 「送信待ち」「変更を送信待ち」「削除を送信待ち」「送れませんでした」 |
| 送れなかったときのダイアログ | 題「送れませんでした」／操作「直して送る」（削除の項目は「もう一度送る」）・「消す」・「閉じる」 |
| 理由（ダイアログの本文） | 日時の範囲の外「日時が記録できる範囲（31日前から今まで）の外です。端末の時計がずれていないか確かめてください。」／行が無い「記録が見つかりませんでした。ほかの端末で削除された可能性があります。」／写真が無い「写真が見つかりませんでした。写真を選び直してください。」／写真の拒否「写真を保存できませんでした。」／ほか「この内容では送れませんでした。」 |
| ログアウトの確認（未送信があるとき） | 「まだ送っていない記録が N 件あります。ログアウトすると、これらは送られません。」（無いときは今の「ログアウトしますか？」） |

## ファイル構成

| ファイル | 役割 | Task |
|---|---|---|
| `lib/features/outbox/models/outbox_item.dart`（新規） | 項目・写真・状態・JSON | 1 |
| `lib/features/outbox/models/outbox_snapshot.dart`（新規） | キューの今の状態（画面が読む） | 1 |
| `lib/features/outbox/data/outbox_store.dart`（新規） | ファイルの読み書き・写真のコピー・消去 | 1 |
| `lib/features/outbox/domain/outbox_merge.dart`（新規） | まとめ方 | 2 |
| `lib/features/outbox/domain/outbox_outcome.dart`（新規） | 結果の分け方・理由のコード | 2 |
| `lib/services/storage_service.dart`・`lib/features/quick_record/data/record_photo_storage.dart`（変更） | 決めたパスへ上げる（重複は成功） | 3 |
| `lib/features/outbox/providers/outbox_queue.dart`（新規） | キューの provider（足す・状態を変える・消す） | 4 |
| `lib/features/outbox/services/outbox_sender.dart`（新規）・`lib/features/quick_record/providers/record_reload.dart`（新規） | 送る係・届いたあとの読み直し | 5 |
| `lib/features/outbox/presentation/outbox_display.dart`・`widgets/outbox_status_notice.dart`・`widgets/outbox_failed_dialog.dart`（新規） | 一覧に重ねる値・件数・ダイアログ | 6 |
| `lib/features/quick_record/providers/record_write_service.dart`・`presentation/widgets/record_write_feedback.dart`（変更） | キューに書いて5秒待つ・文言 | 7 |
| `lib/features/quick_record/presentation/weight_record_sheet.dart`・`exercise_record_sheet.dart`（変更） | 体重・運動のシート | 8 |
| `lib/features/quick_record/presentation/meal_record_sheet.dart`（変更） | 食事のシート | 9 |
| `lib/features/record_reminders/services/record_reminder_sync.dart`（変更） | 送信待ちも記録済みに | 10 |
| `lib/features/weight_records/presentation/screens/weight_record_screen.dart`（変更） | 体重のタブ | 11 |
| `lib/features/meal_records/presentation/screens/meal_record_screen.dart`・`widgets/meal_card.dart`（変更） | 食事のタブ | 12 |
| `lib/features/exercise_records/presentation/screens/exercise_record_screen.dart`・`widgets/exercise_record_card.dart`（変更） | 運動のタブ | 13 |
| `lib/app.dart`・`lib/features/auth/providers/auth_provider.dart`・`settings_screen.dart`・`client_load_error_view.dart`（変更） | 起動・前面・ログアウト | 14 |

テストは `test/` の同じ形の場所に置く（例 `test/features/outbox/data/outbox_store_test.dart`）。

**順序**: Task 1・3 は同時 → 2 → 4 → 5 → 6・7 は同時（6 の件数の知らせが送る係を呼ぶため、5 のあと）→ 8・9・10 は同時 → 11・12・13・14 は同時 → 15・16（コントローラー）

---

### Task 1: 項目とファイルの保存

**目的:** キューの項目の形と、アカウントごとのファイルの読み書きを作る。まだどこからも呼ばない。

1. `lib/features/outbox/models/outbox_item.dart`
   - `enum OutboxOperation { create, update, delete }`・`enum OutboxState { pending, sending, failed }`
   - `class OutboxPhoto` — `const OutboxPhoto.stored(String storedPath)`（もうストレージにある写真。元の記録の写真・推定に使った写真）／`const OutboxPhoto.local(String photoId)`（端末のコピー）。`String uploadPathFor(String uid)` は stored ならそのパス、local なら `'$uid/$photoId.jpg'`。`==`・`hashCode`・JSON
   - `class OutboxPhotoInput`（シートから service へ渡す写真）— `OutboxPhotoInput.stored(String path)`／`OutboxPhotoInput.file(File file)`
   - `class OutboxItem`（不変。`copyWith`・`toJson`・`fromJson`）
     - `id`（項目の id、UUID v4）・`uid`（auth のユーザー）・`clientId`（記録の client_id）・`kind`（`RecordKind`。`lib/features/quick_record/models/record_drafts.dart`）・`operation`・`recordId`
     - `values`（`Map<String, Object?>`。列名 → 値。JSON にできる値だけ。作成: 行の列〈`id`・`client_id`・`source`・`recorded_at`・`images` を除く〉。体重 `weight`・`notes`、食事 `meal_type`・`notes` と推定の列（`mealEstimationColumns` の結果）、運動 `exercise_type`・`memo`・`duration`・`calories`。編集: 変えた列〈`recorded_at`・`images` を除く〉。削除: 空）
     - `recordedAt`（`DateTime?`、UTC。作成で null は「今」、編集で null は「変えない」）・`pressedAt`（`DateTime`、UTC。押した時刻）
     - `photos`（`List<OutboxPhoto>?`。食事だけ。作成で写真なしは null。編集で null は「写真を変えない」、空は「写真をすべて外す」）
     - `deleteOnSuccess`（`List<String>`。届いたあとにストレージから消すパス）
     - `state`・`attempts`（`int`。送り始めるたびに増やす）・`lastReason`（`String?`。最後の失敗の理由のコード）・`queuedAt`（`DateTime`、UTC。並びの順。まとめても変えない）
   - 読めない値（知らない operation・kind・state、必須の欄が無い）は `FormatException`
2. `lib/features/outbox/models/outbox_snapshot.dart`
   - `class OutboxSnapshot` — `uid`（`String?`）・`items`（`List<OutboxItem>`、キューの並び = 足した順）・`photoDirectory`（`String?`。端末のコピーのフォルダの絶対パス。読み込み前・ログインしていなければ null）・`loaded`（`bool`）
   - `File? photoFile(String photoId)`・`List<OutboxItem> itemsOf(RecordKind kind)`・`int pendingCountOf(RecordKind kind)`（待ち＋送信中）・`int failedCountOf(RecordKind kind)`・`int get unsentCount`（すべて）・`static const empty`
3. `lib/features/outbox/data/outbox_store.dart`
   - `abstract class OutboxStore`:
     - `Future<List<OutboxItem>> load(String uid)` — ファイルが無ければ空。読めない（JSON でない・`version` が 1 でない・項目が読めない）ときは、ファイルを `<uid>.json.broken-<ミリ秒>` に移して空を返す（ログに出す。例外は投げない）
     - `Future<void> save(String uid, List<OutboxItem> items)` — `{"version": 1, "items": [...]}`。一時ファイルに書いて `flush` してから rename で置き換える。失敗は `OutboxStorageException` で投げる
     - `Future<String> photoDirectory(String uid)` — `outbox/<uid>/photos` の絶対パス（無ければ作る）
     - `Future<String> copyPhoto(String uid, File source)` — 新しい photoId を決め、`<photoDirectory>/<photoId>.jpg` にコピーして photoId を返す。失敗は `OutboxStorageException`
     - `Future<void> deletePhotos(String uid, Iterable<String> photoIds)` — 無いものは飛ばす。例外は投げない
     - `Future<void> deleteUnreferencedPhotos(String uid, Set<String> keep)` — `keep` に無いコピーを消す（読み込みのときの掃除）。例外は投げない
     - `Future<void> clear(String uid)` — `<uid>.json` と `outbox/<uid>/` を消す。例外は投げない
   - `class OutboxStorageException implements Exception`（`message`・`cause`）
   - `class FileOutboxStore implements OutboxStore` — `FileOutboxStore({Future<Directory> Function()? baseDirectory})`。省略時は `getApplicationSupportDirectory()` の下の `outbox`
   - `@Riverpod(keepAlive: true) OutboxStore outboxStore(Ref ref) => FileOutboxStore();`

**テスト:** 一時フォルダ（`Directory.systemTemp.createTempSync`）を `baseDirectory` に渡す。JSON の往復（すべての欄・stored と local の写真・推定の列の入れ子）、保存して読む、無いファイル、壊れたファイル（脇に退けて空）、別の uid と混ざらない、写真のコピー・消去・掃除、`clear`、`photoFile`・件数の数え方。

**完了条件:** テストが通る。`fvm flutter analyze` で新しい指摘が無い。

---

### Task 2: まとめ方と結果の分け方

**目的:** 設計書 §4.3 のまとめ方と §4.2 の結果の分け方を、純粋な関数で作る。

1. `lib/features/outbox/domain/outbox_merge.dart`
   - `OutboxMergeResult mergeOutboxItem(List<OutboxItem> queue, OutboxItem incoming)`
   - 結果: `items`（新しいキュー）・`itemId`（送る対象。まとめた先か足した項目。消し合って何も残らなければ null）・`mergedIntoExisting`（既存の項目を書き換えた・消したか）・`releasedPhotoIds`（もう使わない端末のコピー）・`releasedUploadPaths`（もう使わない、キューが上げたかもしれない写真のパス = 外れた local の写真の上げる先）
   - 「前の項目」= キューの中で、同じ `kind` と `recordId` の最後の項目
   - 前の項目が無い・送信中 → 後ろに足す
   - 前が作成（待ち・送れなかった）:
     - 編集が来た → 作成に重ねる（`values` は後が勝つ、`recordedAt` は編集に値があれば編集、`photos` は編集が null でなければ編集、`deleteOnSuccess` は合わせる）。状態は待ち、`lastReason` は消す、`attempts`・`queuedAt`・`pressedAt` はそのまま。外れた local の写真は released
     - 削除が来た → 作成を消し、削除も足さない（`itemId` は null）。作成の local の写真はすべて released
   - 前が編集（待ち・送れなかった）:
     - 編集が来た → 1つにまとめる（作成に重ねるときと同じ）
     - 削除が来た → 編集を削除に置き換える（`deleteOnSuccess` は 削除の分 ＋ 編集の分 ＋ 編集の local の写真の上げる先）。編集の local の写真のコピーは released（上げる先は `deleteOnSuccess` に入れたので released には入れない）
   - 前が削除 → 何もしない（`itemId` は前の削除）
   - 前が作成で、作成が来た → 作成を置き換える（ふつうは起きない）
2. `lib/features/outbox/domain/outbox_outcome.dart`
   - `enum OutboxAttemptResult { delivered, retry, failed }`
   - `class OutboxAttemptOutcome` — `result`・`reason`（`String?`）・`error`（`Object?`。シートの中で今までの文言を出すために、元の例外を持つ）
   - 理由のコード（`abstract final class OutboxFailureReason`）: 送れなかった `recordedAtOutOfRange`・`rejected`・`notFound`・`invalid`・`photoMissing`・`photoRejected`／もう一度 `network`・`timeout`・`server`・`auth`・`unknown`
   - `OutboxAttemptOutcome classifyOutboxError(Object error)`:
     - `TimeoutException` → retry・timeout
     - `SocketException`・`HandshakeException`・`http` の `ClientException`・`AuthRetryableFetchException` → retry・network
     - `PostgrestException`: `42501` → failed（`recordWriteRejectionOf` が日時の範囲の外なら recordedAtOutOfRange、ほかは rejected）／`PGRST116` → failed・notFound／`PGRST301`・`PGRST302`（JWT）→ retry・auth／`PGRST000`〜`PGRST003`・`08`〜・`53`〜・`57014`・`40001`・`40P01`・HTTP の 5xx → retry・server／`23`〜・`22`〜・ほかの `PGRST`（1xx・2xx）・HTTP の 4xx → failed・invalid
     - `StorageException`: 5xx・429 → retry・server／JWT・認証（400・401・403 で本文が jwt・token・exp を含む）→ retry・auth／ほかの 4xx → failed・photoRejected
     - `AuthException`（`AuthRetryableFetchException` 以外）: statusCode が null か 5xx → retry・auth、ほか → retry・auth（ログに出す）
     - `PathNotFoundException`・`FileSystemException`（写真のコピーが無い）→ failed・photoMissing
     - ほか → retry・unknown（ログに出す）
   - supabase_flutter の版の中で、通信の失敗・本文が JSON でない 5xx・ストレージの重複がどの例外・どの値になるかは、pub cache のパッケージのソースで確かめ、テストのコメントに書く

**テスト:** まとめ方のすべての枝（前が無い・送信中・作成＋編集・作成＋削除・編集＋編集・編集＋削除・削除のあと・写真の released と deleteOnSuccess・送れなかった作成に重ねると待ちに戻る）、分け方の各例外。

**完了条件:** テストが通る。analyze で新しい指摘が無い。

---

### Task 3: 決めたパスへ写真を上げる

**目的:** 送る係が、決まったパスへ写真を上げられるようにする（重複は成功）。

1. `lib/services/storage_service.dart` — `static Future<void> uploadImageToPath(File file, String path)`。`message-photos` に `upload(path, file)`（upsert しない）を `messageImageUploadTimeout` で待つ。同じパスがもうある（ストレージの重複。409 など、Task 2 と同じく版のソースで確かめる）ときは成功として返す。ほかの失敗・時間切れはそのまま投げる（握りつぶさない）
2. `lib/features/quick_record/data/record_photo_storage.dart` — `RecordPhotoStorage` に `Future<void> uploadToPath(File file, String path)` を足す（`SupabaseRecordPhotoStorage` は注入できる関数で `StorageService.uploadImageToPath` を呼ぶ）。今の `upload`・`uploadForEstimate`・`delete` は変えない。テストの偽物（`test/features/quick_record/fakes.dart` の `RecordPhotoStorage` の偽物）にも足す

**テスト:** `record_photo_storage_test.dart` に、決めたパスで呼ぶ・重複は成功・ほかの失敗は投げる。

**完了条件:** テストが通る。今のテストが壊れない。

---

### Task 4: キューの provider

**目的:** 画面・service・送る係が使うキューを、アカウントごとに持つ。

`lib/features/outbox/providers/outbox_queue.dart` — `@Riverpod(keepAlive: true) class OutboxQueue`（状態は `OutboxSnapshot`）

- `build()`: ログインしているユーザーの id を watch する（`authNotifierProvider` の値の id。`select` で id だけ）。null なら `OutboxSnapshot.empty`。id があれば、まず `uid` だけ入れた読み込み前の状態を返し、続けて読む: `load` → 「送信中」を「待ち」に戻して保存 → 写真のフォルダを読み、どの項目も使っていないコピーを消す → `loaded: true` の状態にする（読み終える前に uid が変わっていたら捨てる）
- 書き換えはすべて1本の順番待ち（前の書き換えが終わってから次）で行い、毎回ファイルに保存してから状態を変える
- `Future<OutboxPhoto> addPhoto(OutboxPhotoInput input)` — stored はそのまま。file は、写真のフォルダの中のファイル（送信待ちの写真をシートに出したもの）なら、ファイル名から photoId を読んでそのまま。ほかはコピーする
- `Future<OutboxEnqueueResult> enqueue(OutboxItem item)` — 読み込みが終わるまで待ってから、`mergeOutboxItem` → 保存 → released のコピーを消す → released の上げる先をストレージから消してみる（`recordPhotoStorageProvider` の `delete`。待たない）。結果は `itemId` と `mergedIntoExisting`。ログインしていない・uid が違う項目は `StateError`。保存の失敗は `OutboxStorageException`
- `Future<void> markSending(String itemId)`（`attempts` を1つ増やす）・`markPending(String itemId, {String? reason})`・`markFailed(String itemId, String reason)`・`resetToPending(String itemId)`（送れなかった削除の「もう一度送る」）
- `Future<void> complete(String itemId)` — 項目を消し、ほかの項目が使っていないコピーを消す
- `Future<void> discard(String itemId)` — 「消す」・シートの中の拒否。項目を消し、local の写真のコピーを消し、その上げる先をストレージから消してみる（待たない）
- `Future<void> clearAccount(String uid)` — そのアカウントのファイルと写真を消す（今のアカウントなら状態も空に）
- `OutboxItem? itemById(String id)`

**テスト:** 偽の `OutboxStore`（メモリ）と偽の写真の保存で、読み込み（送信中を戻す・掃除）、足す・まとめ・状態の変化・`discard`・`complete`・`clearAccount`、uid が変わったら読み直す、順番待ち（同時に足しても両方残る）、保存の失敗で状態が変わらない。

**完了条件:** テストが通る。コード生成をした。analyze で新しい指摘が無い。

---

### Task 5: 送る係

**目的:** キューの項目を送る。シートからの「この項目を先に試す」と、前面にいる間の送り直しの両方をこれで行う。

1. `lib/features/quick_record/providers/record_reload.dart` — `void reloadRecordProviders(Ref ref, RecordKind kind)`。`RecordWriteService._reload` の中身をここへ移し、`RecordWriteService` はこれを呼ぶ（動きは変えない）
2. `lib/features/outbox/services/outbox_sender.dart` — `@Riverpod(keepAlive: true) OutboxSender outboxSender(Ref ref)`
   - 注入: タイマーを作る関数（省略時は `Timer.new`）、間隔の段（省略時は 15秒 → 30秒 → 1分 → 2分 → 5分。5分から先は5分）
   - `void start()` — 顧客が分かったとき（app.dart）。前面として扱い、間隔を最初に戻して送ってみる
   - `void onResumed()` — 前面に戻った。間隔を最初に戻して送ってみる
   - `void onPaused()` — 背面になった。間隔のタイマーを止める（走っている送信は続ける）
   - `void stop()` — ログアウト。タイマーを止め、待っている人には retry（理由 `auth`）で返す。この後は `start` まで送らない
   - `Future<void> sendNow()` — 「今すぐ送る」。間隔を最初に戻して送ってみて、その回が終わるまで待つ
   - `Future<OutboxAttemptOutcome> attemptSoon(String itemId)` — シートから。この項目を先に試し、その1回の結果を返す（走っている回があれば、その後で）。項目がもう無ければ delivered
   - 回の進め方（同時に1回だけ。走っている間に来た要求は、終わったあとに1回にまとめる）:
     1. ログインしているユーザーとキューの uid が同じで、`start` 済みでなければ何もしない
     2. 送れる項目 = 待ちで、キューの中でそれより前に同じ `kind`・`recordId` の項目が無いもの。先に試す項目が送れるならそれ、ほかはキューの並びの順
     3. `markSending` → 送る → 結果で分ける
     4. delivered → `complete` → `reloadRecordProviders` → リマインダーを予約し直す（`recordReminderSyncProvider.refresh(reason: 'record_saved')`。待たない）→ `deleteOnSuccess` をストレージから消してみる（待たない）→ 間隔を最初に戻す → 次へ
     5. retry → `markPending(reason)` → 通信の失敗・時間切れ・auth ならこの回をやめる。server・unknown なら次の項目へ（計画上の判断 21）。回の終わりに待ちが残っていれば、前面なら間隔のタイマーを1段進めて掛ける
     - 送る前と送ったあとに、ログイン中の uid が項目の uid と同じか確かめる。違えば結果を使わず（`complete`・`markFailed` をしない）、`markPending(reason: auth)` でこの回をやめる（計画上の判断 19）
     6. failed → `markFailed(reason)` → 次へ
     7. 項目の結果を、`attemptSoon` で待っている人に返す
   - 送り方:
     - 写真（食事で `photos` があるとき）: local の写真を順に `uploadToPath(コピーのファイル, 上げる先)`。コピーが無ければ failed・photoMissing。stored はそのまま
     - 作成: 日時 = `recordedAt` があればそれ、無ければ `attempts`（`markSending` で増やしたあと）が2以上なら `pressedAt`、1なら null（サーバーの時刻）。`attempts` が2以上なら、INSERT のあとに計画上の判断 20 の UPDATE も行う。体重 `weightRepositoryProvider.createWeightRecord`、食事 `mealRepositoryProvider.createMealRecord`（`images` は写真の上げる先の並び。無い・空なら null。推定の列は `values` の `meal_type`・`notes` 以外）、運動 `exerciseRepositoryProvider.createExerciseRecord`
     - 編集: `values` ＋（`recordedAt` があれば `recorded_at`）＋（`photos` が null でなければ `images` = 上げる先の並び、空なら null）を `update…RecordColumns(recordId, changes)`。変える列が無ければ delivered
     - 削除: `delete…Record(recordId)`
     - 例外は `classifyOutboxError` で分ける
   - 顧客の id は項目の `clientId` を使う（`currentClientIdProvider` は見ない）

**テスト:** 偽のキュー（または偽の store を入れた本物のキュー）・偽の repository・偽の写真の保存・タイマーを記録する関数で: 同時に1回、古い順・先に試す項目、同じ記録の順番、送れなかった項目を飛ばす、retry でやめて間隔を掛ける（15秒 → 30秒 → … → 5分で止まる、成功・前面に戻ったら最初から、背面ではタイマーを掛けない）、日時の規則（1回目は null・2回目から押した時刻・選んだ日時）、写真を上げてから書く・写真の途中の失敗は retry、23505 の読み直し（repository が返す）で delivered、編集の列・削除、`attemptSoon` の返り値、`stop` のあとは送らない。

**完了条件:** テストが通る。今の `record_write_service_test.dart` が通る。コード生成をした。analyze で新しい指摘が無い。

---

### Task 6: 一覧に重ねる値・件数・送れなかったときのダイアログ

**目的:** 記録のタブ3つが使う共通の部品を作る（タブへの組み込みは Task 11〜13）。

1. `lib/features/outbox/presentation/outbox_display.dart`（純粋な関数）
   - `enum OutboxRowLabel { pending, pendingUpdate, pendingDelete, failed }` と、文言の表のラベルの文字列
   - `class OutboxListEntry<T>` — `record`（出す値）・`label`（null なら届いている行のまま）・`item`（重なっている項目）・`localPhotos`（`Map<String, File>`。上げる先のパス → 端末のコピー。食事だけ）・`canEdit`（送信待ちの作成・編集の行、ラベルの無い手入力の行）・`isFailed`
   - `class OutboxOverlay<T>` — `leading`（一覧の先頭に出す、その種類の作成の項目〈待ち・送信中・送れなかった〉を、届いている行に同じ id が無いものだけ、日時の新しい順）・`OutboxListEntry<T> decorate(T serverRow)`（その行の最後の編集・削除の項目を重ねる。編集は値を重ねる）
   - `weightOutboxOverlay`・`mealOutboxOverlay`・`exerciseOutboxOverlay`（`OutboxSnapshot` から作る）。作成の項目から作る行の値: id = `recordId`、client_id、`source = 'manual'`、`values` の列、日時 = `recordedAt` か `pressedAt`（端末の時刻にして出す）、作成時刻 = `pressedAt`。食事の `images` は写真の上げる先の並び、`localPhotos` は local の写真の上げる先 → コピーのファイル
   - 理由のコード → ダイアログの本文（文言の表）
2. `lib/features/outbox/presentation/widgets/outbox_status_notice.dart` — `OutboxStatusNotice({required RecordKind kind})`（ConsumerWidget）。送信待ちがあれば `FcInlineNotice.info`（「送信待ち N 件」・「今すぐ送る」→ `outboxSenderProvider.sendNow()`。終わってもその種類の送信待ちが残っていればトースト「まだ送れていません。つながったら送ります」）。送れなかったものがあれば `FcInlineNotice.warning`（「送れなかった記録が N 件あります」。操作なし）。どちらも無ければ何も出さない（高さ0）
3. `lib/features/outbox/presentation/widgets/outbox_failed_dialog.dart` — `Future<OutboxFailedAction?> showOutboxFailedDialog(BuildContext context, {required OutboxItem item})`。題・理由・操作（文言の表）。`OutboxFailedAction { fix, retry, discard }` を返す（閉じたら null）。項目の操作はダイアログの外（呼ぶ側）で行う
4. プレビュー関数（件数の知らせ: 送信待ちだけ・両方。ダイアログの中身）

**テスト:** 重ね方（作成の行・届いた行と同じ id は出さない・編集を重ねる・削除のラベル・送れなかった・食事の写真）、件数の知らせ（出る・出ない・「今すぐ送る」）、ダイアログ（理由ごとの操作・返り値）。

**完了条件:** テストが通る。analyze で新しい指摘が無い。

---

### Task 7: 保存の service をキューに通す

**目的:** シートの作成・編集・削除を、キューに書いてから送り、5秒だけ待つ形にする（「トレーナーにも送る」は変えない）。

1. `lib/features/quick_record/presentation/widgets/record_write_feedback.dart`
   - `enum RecordSubmitOutcome { delivered, queued }`
   - `RecordWriteAction` に `queuedText`（作成・編集・削除の「送信待ちにしました」の文言。送るは使わない）
   - `recordWriteFailureText` は `OutboxStorageException` のとき「端末に保存できませんでした。もう一度お試しください。」
2. `lib/features/quick_record/providers/record_write_service.dart`
   - `const Duration recordQueueWait = Duration(seconds: 5);`
   - `createWeight`・`createMeal`・`createExercise`・`updateWeight`・`updateMeal`・`updateExercise`・`deleteRecord` は `Future<RecordSubmitOutcome>` を返す
   - 流れ: 項目を作る（`id` は新しい UUID v4、`uid` はログインしているユーザー、`clientId` は今の顧客、`pressedAt`・`queuedAt` は今〈UTC〉）→ `outboxQueue.enqueue`（失敗はそのまま投げる）→ リマインダーを予約し直す（`reason: 'record_queued'`。待たない）→ `itemId` が null なら delivered → `outboxSender.attemptSoon(itemId)` を `recordQueueWait` まで待つ → delivered は delivered、retry と時間切れは queued、failed は（`mergedIntoExisting` でなければ `discard`）してから `outcome.error`（無ければ `StateError`）を投げる
   - 食事の写真は `List<OutboxPhotoInput>` で受け取り、`addPhoto` で `OutboxPhoto` にしてから項目に入れる。`createMeal` の写真が無ければ `photos` は null
   - 編集の差分の取り方は今のまま（元の行と比べ、変えた列だけ）。食事の写真は、元の `images` と新しい並びの上げる先を比べ、違えば `photos` を入れ、元にあって新しい並びに無いパスを `deleteOnSuccess` に入れる。変える列も写真も無ければ、キューに入れずに delivered
   - 削除: 食事は `imagePaths`（記録の写真）を `deleteOnSuccess` に入れる
   - 今の `_afterSave`・写真の削除は、届いたあとに送る係が行うので、作成・編集・削除からは外す（「トレーナーにも送る」は今のまま）
   - ログインしていない・顧客が分からないときは、今と同じく送らずに `StateError`

**テスト:** `record_write_service_test.dart` を書き換える: キューに書いてから送る、5秒以内に届いた・拒否（新しい項目は消える／まとめた項目は残る）・通信の失敗（すぐ queued）・5秒の時間切れ（queued。送信は続く）、削除で作成と消し合う（delivered、送らない）、編集で差分が無いとキューに入れない、食事の写真（コピー・既存の写真・外した写真の deleteOnSuccess）、端末に書けない、「トレーナーにも送る」は今のまま。時間切れは注入した待ち時間（テストでは短く）で試す。

**完了条件:** テストが通る。シートのテスト（`test/features/quick_record/presentation/`）が型の変更で壊れたら、偽物の返り値を合わせる最小の直しだけ入れる（シートの振る舞いの変更は Task 8・9）。analyze で新しい指摘が無い。

---

### Task 8: 体重・運動のシート

**目的:** 体重・運動のシートを、送信待ちに対応させる。

- 主ボタン・削除: service の結果が delivered なら今までどおり閉じて「記録しました」など、queued なら閉じて `queuedText` のトースト。拒否・端末に書けないは今までどおりシートの中（入力は残す）
- シートの戻り値を、操作と結果（delivered / queued）の組にし、`showWeightRecordSheet`・`showExerciseRecordSheet` がそれでトーストを選ぶ
- 送信待ちの行から開いたとき（`editing` が送信待ちの値を重ねた行）も、今の編集と同じに動く（題名・「保存」・「この記録を削除」）
- 保存中にシートを閉じられないのは今のまま（service が最長5秒で返る）

**テスト:** `weight_record_sheet_test.dart`・`exercise_record_sheet_test.dart` に、queued で閉じてトースト、delivered は今までどおり、拒否はシートの中、端末に書けない。

**完了条件:** テストが通る。analyze で新しい指摘が無い。

---

### Task 9: 食事のシート

**目的:** 食事のシートを、送信待ちに対応させる。

- 「トレーナーにも送る」がオフのとき、シートは写真を上げない。並んでいる写真（`RecordPhoto`）を `OutboxPhotoInput` にして service へ渡す（記録に入っている写真は stored、選んだ写真は file）。推定ありは、推定に使った写真のパス（stored）を渡す
- 「トレーナーにも送る」がオンのとき・「AI で推定」は今のまま（シートが写真を上げる）
- 閉じたあとの後片付け（上げたが使わなかった写真を消す）は、送るとき・推定のときに上げた分だけに残す
- `showMealRecordSheet` に `localPhotos`（`Map<String, File>`。上げる先のパス → 端末のコピー）を足す。編集で、`editing.images` のパスがここにあれば、その写真は `RecordPhoto.file(コピー)` で並べる（送信待ちの行から開いたとき）
- 結果の扱いは Task 8 と同じ（queued のトースト・拒否はシートの中）

**テスト:** `meal_record_sheet_test.dart` に、写真を上げずに service へ渡す、送信待ちの写真で開く、queued で閉じてトースト、送るとき・推定のときは今のまま。

**完了条件:** テストが通る。analyze で新しい指摘が無い。

---

### Task 10: リマインダー

**目的:** 送信待ちの記録を、今日の分の記録済みとして扱う（D4）。

- `RecordReminderSync` に、今日（日本時間）の送信待ちの作成から記録済みの項目を返す関数を注入する（省略時は空）。provider では `outboxQueueProvider` の状態から作る: そのユーザーの項目で、作成・待ちか送信中、日時（`recordedAt`、無ければ `pressedAt`）が今日。体重 → 体重、食事 → `values['meal_type']` が breakfast・lunch・dinner ならその項目
- 予約し直すときに、DB の結果・送ったメッセージからの推定と合わせる

**テスト:** `test/features/record_reminders/services/` に、送信待ちの体重・夕食で今日の分が止まる、昨日の日時・送れなかったものは数えない、別のユーザーの項目は数えない。

**完了条件:** テストが通る。analyze で新しい指摘が無い。

---

### Task 11〜13: 記録のタブ（体重・食事・運動）

**目的:** それぞれのタブに、送信待ちの件数・行・ラベル・送れなかったときの操作を出す。

共通:
- 「〜を記録」のボタンのすぐ上に `OutboxStatusNotice(kind: …)`
- 一覧は、`…OutboxOverlay(ref.watch(outboxQueueProvider))` の `leading` を先頭に、届いている行は `decorate` して出す。食事・運動で日付ごとに分けているなら、送信待ちの作成はその日時の日に入れる
- ラベルは行の補足（出どころのラベルと同じところ）に文字で出す。読み上げにも足す
- 押したとき: `canEdit` の行 → 今の編集のシート（`editing: entry.record`。食事は `localPhotos` も）／削除を送信待ちの行 → 押せない／送れなかった行 → `showOutboxFailedDialog` → fix はシート（保存で項目にまとめて待ちに戻る）、retry は `resetToPending` と `sendNow`、discard は `discard`
- 一覧の読み込みに失敗していても、送信待ちの行は出す（届いている行が無いだけ）
- グラフ・集計・カレンダーは今のまま（送信待ちを入れない）

Task 11 は体重（`weight_record_screen.dart`）、Task 12 は食事（`meal_record_screen.dart`・`meal_card.dart`。`MealCard` に `localPhotos` を渡せるようにし、そのパスは端末のファイルで出す）、Task 13 は運動（`exercise_record_screen.dart`・`exercise_record_card.dart`）。

**テスト:** 画面のテストに、件数の知らせ、送信待ちの行が先頭に出る、ラベルと読み上げ、届いた行と同じ id は出さない、押したときの動き（編集のシート・押せない・ダイアログ）。

**完了条件:** テストが通る。プレビュー関数を直した。analyze で新しい指摘が無い。

---

### Task 14: 起動・前面・ログアウト

**目的:** 送る係を動かし・止め、ログアウトでキューを消す（D6）。

1. `lib/app.dart` — 顧客が分かったとき（`_startRecordRemindersIfNeeded` と同じところ）に `outboxSenderProvider.start()`。前面に戻ったら `onResumed()`、`paused`・`hidden` で `onPaused()`
2. `lib/features/auth/providers/auth_provider.dart` — `signOut()` で、サインアウトの前に uid・送る係・キューを読んでおき、サインアウトの片付けのあとに `stop()` と `clearAccount(uid)`（サインアウトが例外を投げても行う）。`_signOutStaleSessionIfNeeded` は変えない（残す）
3. `settings_screen.dart` の `_showLogoutDialog` — `outboxQueueProvider` の `unsentCount` が1以上なら本文を文言の表の文に（N は件数）
4. `client_load_error_view.dart` — `unsentCount`（`int`、既定 0）を受け取り、同じ文に。app.dart が渡す

**テスト:** `signOut` でキューが消える・残ったセッションのサインアウトでは消えない（できる範囲）、ログアウトの確認の文言（未送信あり・なし）、読み込み失敗の画面の文言、前面・背面で送る係が呼ばれる（できる範囲）。

**完了条件:** テストが通る。analyze で新しい指摘が無い。

---

### Task 15: 通しの確認（コントローラー）

- `fvm flutter test` の全体・`fvm flutter analyze`（開始時と同じ指摘の数）
- QA（隔離スタック `fc-qa1002`。kong を `docker stop` すると通信がすぐ失敗、`docker pause` すると返事が無い）:
  - iOS: 圏外（stop）で体重 → すぐ閉じて「送信待ちにしました」→ 一覧の先頭に「送信待ち」・件数 → アプリを終了 → kong を戻して起動 → 1件だけ届き、日時は押した時刻／返事が無い（pause）で運動 → 5秒で閉じる → 戻すと届く／食事（写真あり）の送信待ち → 届いたら写真も出る・ストレージに写真が増えていない／送信待ちの編集・削除（消し合う）／すでにある行の編集・削除の送信待ち／送れなかった（送信待ちの編集の対象の行を DB で先に消す）→ ダイアログ →「消す」／「今すぐ送る」／ログアウトの確認と消去・リマインダー（送信待ちの夕食で今日の分が止まる）
  - Android: 圏外で体重・食事（写真あり）→ 届く、戻るボタン、件数の知らせ
  - 文字 2.0・ダーク（iOS）

### Task 16: docs・PR（コントローラー）

- `docs/tasks/IMPLEMENTATION_TASKS.md`（10.4 の PR1）・`docs/tasks/lessons.md`・`fit-connect-mobile/CLAUDE.md`（Outbox の節）
- 1つのコミットにまとめて push、PR（#144 のマージ後に develop へ載せ直す）
