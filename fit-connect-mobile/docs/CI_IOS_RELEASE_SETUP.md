# iOS CI 手順書 ― 初回セットアップから TestFlight まで

対応計画書: `CI_IOS_RELEASE_PLAN.md`
対象者: 優哉（初回セットアップ担当）。所要時間の目安: §1〜§4 で 60〜90 分、§5〜§7 は CI を回しながら。
前提: Apple Developer Program 登録済み、GitHub リポジトリ `hoshiyuu0320/fit-connect` への管理権限あり。

用語を先に:
- **App Store Connect**: アプリを Apple に登録し、審査に出すための管理画面（ブラウザで操作）
- **TestFlight**: 審査前に自分の iPhone で試せる、Apple 公式の配布の仕組み
- **GitHub Secrets**: GitHub リポジトリに保存する暗号化された秘密情報置き場。CI だけが読み出せる
- **プロビジョニングプロファイル**: 「このアプリを、この証明書で、配布してよい」という Apple 発行の許可証ファイル

---

## §1. App Store Connect にアプリを登録する（Phase 0）

CI で TestFlight に上げるには、受け皿のアプリ登録が先に必要。

1. アプリ名を決める（現在、第一候補「フィットコネクト｜トレーナーと続ける記録」／第二候補「FIT-CONNECT｜トレーナーと続けるフィットネス記録」で未決定）
2. App Store Connect →「マイ App」→「＋ 新規 App」
   - プラットフォーム: iOS
   - バンドル ID: `com.fitconnect.fitConnectMobile` を選択
   - SKU: `fit-connect-mobile-ios`（推奨、後から変更不可）
3. 登録できたら、この手順書の残りへ進める

## §2. App Store Connect API キーを作る

CI が TestFlight へアップロードするための鍵。Apple ID のパスワードは CI に渡さない。

1. App Store Connect →「ユーザーとアクセス」→「統合」→「App Store Connect API」
2. 「キーを生成」→ 名前 `GitHub Actions CI`、アクセス「App 管理」
3. 発行された **.p8 ファイルをダウンロード**（ダウンロードは1回だけ）
4. 画面に出る **キー ID** と **Issuer ID** を控える
5. .p8 ファイルはパスワードマネージャ等へ保管し、チャットやメールに貼らない

## §3. 配布用証明書とプロファイルを用意する

手元の Mac で1回だけ行う作業（Xcode が入っていれば自動化できる）。

1. Xcode → Settings → Accounts で Apple ID を確認
2. 「Manage Certificates」→「＋」→「Apple Distribution」を作成
3. キーチェーンアクセスで、その証明書（秘密鍵付き）を **.p12 形式で書き出し**、書き出し用パスワードを設定する
4. Apple Developer サイト → Certificates, Identifiers & Profiles → Profiles
   - 「＋」→「App Store Connect」を選び、App ID `com.fitconnect.fitConnectMobile` と §3-2 の証明書を指定して生成
   - **.mobileprovision ファイルをダウンロード**

## §4. GitHub Secrets に登録する

リポジトリ → Settings → Secrets and variables → Actions →「New repository secret」。
ファイルの中身は base64 化してから登録する（Mac のターミナルで変換）:

```bash
base64 -i AuthKey_XXXXXXXXXX.p8 | pbcopy        # APIキーの中身
base64 -i distribution.p12 | pbcopy             # 証明書
base64 -i fitconnect.mobileprovision | pbcopy   # プロファイル
base64 -i assets/.env | pbcopy                  # 本番設定ファイル（fit-connect-mobile/ で実行）
```

| Secret 名 | 中身 |
|---|---|
| `APP_STORE_CONNECT_API_KEY_ID` | §2 のキー ID（そのまま文字列） |
| `APP_STORE_CONNECT_ISSUER_ID` | §2 の Issuer ID（そのまま文字列） |
| `APP_STORE_CONNECT_API_KEY_BASE64` | .p8 ファイルの base64 |
| `IOS_CERTIFICATE_BASE64` | .p12 ファイルの base64 |
| `IOS_CERTIFICATE_PASSWORD` | §3-3 で設定した書き出し用パスワード |
| `IOS_PROVISIONING_PROFILE_BASE64` | .mobileprovision の base64 |
| `PROD_ENV_BASE64` | `assets/.env`（本番用）の base64 |

注意: `assets/.env` はリポジトリに無い（gitignore 対象）。CI はこの Secret から復元する。
**中身が本番向き（本番 Supabase 等）かどうかは、登録前に手元で必ず目視確認する**（CI は中身を検証できない）。

## §5. ワークフローと ExportOptions を置く

追加するファイル（この手順書と同時に実装する想定）:

- `.github/workflows/ios-testflight.yml` ― 手動実行で TestFlight まで行くワークフロー
- `fit-connect-mobile/ios/ExportOptions.plist` ― 手動署名用の書き出し設定

`ExportOptions.plist` の中身:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>teamID</key><string>HNKWT8DU57</string>
  <key>signingStyle</key><string>manual</string>
  <key>stripSwiftSymbols</key><true/>
  <key>provisioningProfiles</key>
  <dict>
    <key>com.fitconnect.fitConnectMobile</key><string>fit-connect App Store</string>
  </dict>
</dict>
</plist>
```

ワークフローの要点（実装時にこの通りにすること）:

- ランナー: `macos-15`、Flutter は **3.41.9 を厳密指定**（`subosito/flutter-action@v2` の `flutter-version: '3.41.9'`）。**latest 禁止**（3.44 以降は lucide_icons が壊れる）
- `PROD_ENV_BASE64` を復号して `fit-connect-mobile/assets/.env` に配置し、存在しなければジョブを落とす
- 証明書を一時キーチェーンへ、プロファイルを `~/Library/MobileDevice/Provisioning Profiles/` へ配置
- ビルド番号は `${{ github.run_number }}` にオフセット（例: +100）を足して `--build-number` で渡す
- `flutter build ipa --release --export-options-plist=ios/ExportOptions.plist`
- アップロードは fastlane を使う: `fastlane pilot upload`（API キーは §4 の Secrets から渡す）

## §6. 初回実行と確認

1. GitHub → Actions →「iOS TestFlight」→「Run workflow」（対象ブランチ: `develop/1.0.0`）
2. 失敗したら、まずログのどのステップで落ちたかを見る（§8 の対処表）
3. 成功後、App Store Connect → TestFlight にビルドが現れるまで数分〜数十分待つ
   （Apple 側の処理待ち。「処理中」の間はまだ触れない）
4. iPhone の TestFlight アプリでインストールし、次を確認する:
   - 起動する
   - ログインできる（本番 Supabase に繋がっている証拠）
   - 主要画面（ホーム／メッセージ／記録）が表示される

## §7. 審査提出用ビルドを作るとき

1. §6 と同じワークフローを実行（提出用と割り切るビルド番号になる）
2. TestFlight で実機確認を通す
3. App Store Connect でそのビルドを選び、スクリーンショット・説明文・プライバシー申告・
   法務ページ URL 等の提出物（別チェックリスト管理）と揃えて「審査へ提出」

## §8. よくある失敗と対処

| 症状 | 対処 |
|---|---|
| Flutter のバージョン違いでコンパイルエラー | ワークフローの `flutter-version` が `3.41.9` か確認。ローカルの fvm と揃える |
| `No signing certificate found` 系 | `IOS_CERTIFICATE_BASE64` の再登録（base64 化し直し）と、証明書の期限を確認 |
| `No matching provisioning profile` 系 | プロファイル内の証明書・Bundle ID が一致しているか。作り直して Secret を差し替え |
| TestFlight に上がらない／認証エラー | API キーのキー ID・Issuer ID の取り違え、.p8 の base64 化ミスを確認 |
| アプリは起動するがログインできない | `PROD_ENV_BASE64` の中身が本番向きでない可能性。手元の `assets/.env` と突き合わせる |
| ビルド番号の重複エラー | 手元ビルドを TestFlight に上げていないか確認。以後は CI 採番に一本化 |

## §9. 困ったときのフォールバック

CI の署名まわりで半日以上詰まったら、無理に続けず従来手順（手元 Mac でビルド →
Xcode Organizer / Transporter でアップロード）に切り替えてリリースを優先する。
CI 化は提出後にも続けられる。
