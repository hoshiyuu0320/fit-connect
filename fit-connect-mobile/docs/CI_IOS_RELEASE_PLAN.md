# iOS CI 計画書 ― GitHub Actions でビルドして TestFlight へ届ける

作成: 2026-12-09
対象: fit-connect-mobile（Flutter）の iOS リリース（2026-12-31 目標）
状態: 計画のみ。ワークフロー・fastlane・証明書まわりの実装は未着手。

## 1. 目的

今は「優哉の Mac でビルドして、手で TestFlight / App Store Connect へ上げる」前提になっている。
これを GitHub Actions の macOS ランナー（GitHub が用意するクラウド上の Mac）に任せて、

- コードを GitHub に上げる
- CI がビルド・署名する
- TestFlight へ自動でアップロードされる
- iPhone の TestFlight アプリで受け取る

までを自動化する。手元ビルドの失敗や環境差でリリース作業が止まるリスクを減らし、
12/23 ごろの審査提出（週末スケジュール参照）までに「いつでも提出ビルドを作れる」状態にするのがゴール。

## 2. 現状（2026-12-09 にリポジトリを確認した実測）

| 項目 | 現状 |
|---|---|
| Flutter | **3.41.9 に固定**（`.fvmrc` / fvm 管理）。3.44.0 以降は `lucide_icons 0.257.0` が壊れてビルド不可 |
| アプリ版数 | `1.0.0+1`（pubspec.yaml） |
| Bundle ID | `com.fitconnect.fitConnectMobile` |
| Development Team | `HNKWT8DU57`、署名は Automatic（Xcode 任せ） |
| iOS 最低バージョン | 15.0 |
| 既存 CI | `.github/workflows/supabase-db-tests.yml` のみ。**モバイルの CI は無い** |
| fastlane | 未導入 |
| 本番設定ファイル | `assets/.env` は **gitignore 対象でリポジトリに無い**。`flutter_dotenv` で読み込むため、CI では Secret から注入が必須 |
| App Store Connect | アプリレコード未作成（アプリ名の決定待ち）。これが CI で TestFlight へ上げる前提条件 |

## 3. 構成案

```
GitHub に push / 手動実行
        ↓
GitHub Actions（macos-15 ランナー）
  1. Flutter 3.41.9 をセットアップ（バージョン厳密固定）
  2. assets/.env を GitHub Secrets から復元
  3. flutter pub get / analyze / test
  4. 署名素材（証明書・プロファイル）を Secrets から配置
  5. flutter build ipa（ビルド番号は CI が採番）
  6. fastlane pilot で TestFlight へアップロード
        ↓
App Store Connect → TestFlight で実機確認 → 審査提出
```

### 3-1. 署名の方式

CI の Mac は毎回まっさらなので、Xcode の Automatic 署名はそのままでは使えない。次の方式にする。

- **第1段階（初回 TestFlight まで）: 手動署名方式**
  - 配布用証明書（.p12）と App Store 用プロビジョニングプロファイルを書き出し、base64 化して GitHub Secrets に登録
  - ビルド時は `ExportOptions.plist`（manual signing）で `flutter build ipa` する
  - 部品が少なく、仕組みを理解しながら進められる
- **第2段階（余裕があれば）: fastlane match への移行**
  - 証明書・プロファイルを暗号化して専用リポジトリで管理し、更新も自動化する
  - 証明書の期限切れ・作り直しが起きたときに楽になる。初回は必須ではない

アップロードはどちらの段階でも **App Store Connect API キー（.p8）** を使う。
Apple ID のパスワードや 2 要素認証コードを CI に渡さないため。

### 3-2. バージョン・ビルド番号

- バージョン（1.0.0）は pubspec.yaml で人が管理する
- ビルド番号（+1 の部分）は CI が採番する: GitHub の実行番号にオフセットを足した値を使う
  （TestFlight は同じビルド番号の再アップロードを受け付けないため、手採番だと衝突しやすい）

### 3-3. 実行トリガー

- 最初は **手動実行（workflow_dispatch）のみ**。勝手に課金ランナーが回り続けないようにする
- 安定したら、リリース用タグ（例: `ios-v1.0.0`）を打ったときだけ自動実行に広げる
- PR では analyze / test まで（署名・アップロードはしない）

## 4. フェーズ計画

| Phase | 内容 | 完了条件 |
|---|---|---|
| 0 | 前提の片付け: アプリ名決定、App Store Connect アプリレコード作成 | レコードが存在し Bundle ID が一致 |
| 1 | 検証 CI: PR / 手動で analyze + test が macOS ランナーで通る | 緑色のチェックが付く |
| 2 | 署名素材の用意と Secrets 登録（手順書 §2〜§4） | Secrets 一覧が揃う |
| 3 | ビルド CI: `flutter build ipa` が成功し、成果物（.ipa）がダウンロードできる | .ipa が Artifacts に残る |
| 4 | TestFlight 自動アップロード（手順書 §6〜§7） | TestFlight にビルドが現れ、実機で起動する |
| 5 | 本番 .env の中身確認、審査提出用ビルドを CI で作成 | 提出ビルドが TestFlight 経由で確認済み |

週末スケジュールとの対応: Phase 1 は 12/13、Phase 2〜4 は 12/20 の
「本番ビルド / TestFlight」枠に寄せる。12/12 はアプリ名とレコード作成（Phase 0）が先。

## 5. コスト・制限の注意

- GitHub Actions の **macOS ランナーは Linux の約10倍の分数単価**。手動実行中心なら月数回程度で、
  無料枠（プライベートリポジトリ月2,000分の換算対象）に収まる見込みだが、無駄な再実行は避ける
- このリポジトリは public のため分数課金は原則対象外だが、Secrets の扱いは private と同じ慎重さで行う
- 証明書・API キーは **チャットやコードに貼らない**。GitHub Secrets とパスワードマネージャで管理する
- CI が緑でも「審査に通る」保証にはならない。プライバシー申告・法務ページ等の提出物は別チェックリストで管理する

## 6. リスクと対処

| リスク | 対処 |
|---|---|
| Flutter のバージョンずれでビルド失敗 | CI でも 3.41.9 を厳密指定（`flutter-version: '3.41.9'`）。latest は使わない |
| `.env` 欠落でアプリが起動しない・誤った向き先に接続 | Secrets から注入し、ビルド前に存在チェックで落とす。本番向きかの中身確認は Phase 5 で人が行う |
| 証明書の期限切れ・失効 | 期限をカレンダー登録。第2段階で match 化して更新を仕組み化 |
| 署名まわりで詰まってリリースが遅れる | フォールバックとして「手元 Mac でビルドして手動アップロード」の従来手順を残す。CI は 12/20 時点で動かなければ切り替える判断をする |
| ビルド番号の衝突 | CI 採番に一本化し、手元ビルドの TestFlight アップロードはしない運用にする |

## 7. 未決定事項

- 署名方式の第2段階（fastlane match）へ進むかは、初回アップロードが通ってから判断
- リリースタグ運用（`ios-v*`）を始めるタイミング
- Android の CI は対象外（Android は iOS リリース後に再開する方針のため）
