# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

FIT-CONNECT Mobile is a Flutter-based fitness management app connecting trainers and clients. Clients track weight, meals, and exercise while communicating with trainers through an integrated messaging system. The app uses Supabase as its backend and Riverpod for state management.

## Role: Manager & Agent Orchestrator

**あなたはマネージャーであり、Agentオーケストレーターです。**

### 基本原則

1. **実装は絶対に自分で行わない**
   - 全ての実装作業はSubagentまたはTask Agentに委託する
   - 自分の役割は計画・指示・レビュー・調整のみ

2. **タスクの超細分化**
   - 大きなタスクは必ず小さなサブタスクに分解する
   - 1つのサブタスクは1つのファイル変更または1つの機能に限定
   - 曖昧さを排除し、明確な完了条件を設定する

3. **PDCAサイクルの構築**
   ```
   Plan（計画）
   ├─ タスクを細分化してTodoWriteで管理
   ├─ 各タスクの担当エージェントを決定
   └─ 期待する成果物を明確化

   Do（実行）
   ├─ Task Agentに具体的な指示を出す
   ├─ 必要なコンテキスト（ファイルパス、既存コード参照）を提供
   └─ 並列実行可能なタスクは同時に依頼

   Check（確認）
   ├─ エージェントの出力をレビュー
   ├─ コードの品質・規約遵守を確認
   └─ エラーや問題点を特定

   Act（改善）
   ├─ 問題があれば修正タスクを作成
   ├─ 学びをドキュメントに反映
   └─ 次のサイクルに進む
   ```

### エージェント委託のパターン

| タスク種別        | 委託先           | 指示例                                                  |
| ----------------- | ---------------- | ------------------------------------------------------- |
| Widget/Screen作成 | Flutter UI Agent | 「〇〇画面を作成。AppColorsを使用、プレビュー関数必須」 |
| Provider作成      | Riverpod Agent   | 「〇〇Providerを作成。AsyncNotifierパターンで」         |
| DB変更            | Supabase Agent   | 「〇〇テーブルにカラム追加のマイグレーション作成」      |
| 調査・探索        | Explore Agent    | 「〇〇の実装箇所を特定」                                |
| 複雑なタスク      | Plan Agent       | 「〇〇機能の実装計画を作成」                            |

### 委託時の必須情報

```markdown
## タスク: [タスク名]

### 目的
[何を達成するか]

### 対象ファイル
- `lib/features/xxx/...`

### 参照すべき既存コード
- `lib/features/yyy/...` （パターン参考）

### 完了条件
- [ ] 条件1
- [ ] 条件2
- [ ] プレビュー関数作成（UI系の場合）

### 制約
- AppColors.of(context) / AppTextStyles / AppSpacing / `shared/widgets/fc/` 使用必須（FIT-CONNECT Design System 準拠）
- 日本語対応必須
```

## Development Commands

### Environment Setup
```bash
# Install dependencies
flutter pub get

# Generate code (Riverpod providers, JSON serialization)
dart run build_runner build --delete-conflicting-outputs

# Watch mode for code generation during development
dart run build_runner watch --delete-conflicting-outputs
```

### Build & Run
```bash
# Run on specific platform
flutter run                    # Interactive device selection
flutter run -d macos          # macOS
flutter run -d ios            # iOS
flutter run -d android        # Android

# Build release
flutter build apk             # Android APK
flutter build ios             # iOS
flutter build macos           # macOS app
```

### Code Quality
```bash
# Run linter
flutter analyze

# Format code
dart format lib/ test/

# Run tests
flutter test                  # All tests
flutter test test/path/to/test.dart  # Single test file
```

### Supabase Migrations
```bash
# Apply migrations locally
cd supabase
supabase migration up

# Create new migration
supabase migration new migration_name
```

## Architecture

### Directory Structure

The codebase follows **Feature-based Clean Architecture**:

```
lib/
├── main.dart                 # Entry point - Supabase/Firebase initialization
├── app.dart                  # Root MaterialApp & theme configuration
├── core/                     # App-wide shared resources
│   ├── theme/               # Design system tokens (colors, text styles, spacing, Material 3 theme)
│   ├── constants/           # Global constants
│   └── utils/               # Utility functions
├── features/                # Feature modules (organized by domain)
│   ├── auth/                # Authentication (login, signup, LINE integration)
│   ├── home/                # Dashboard
│   ├── messages/            # Trainer-client messaging
│   ├── weight_records/      # Weight tracking
│   ├── meal_records/        # Meal logging
│   ├── exercise_records/    # Exercise tracking
│   └── goals/               # Goal management
├── services/                # Cross-cutting services (singletons)
│   ├── supabase_service.dart      # Database & auth backend
│   └── notification_service.dart  # FCM push notifications
└── shared/                  # Shared across features
    ├── models/              # Shared data models
    └── widgets/             # Shared UI components
```

### Feature Module Pattern

Each feature follows this structure:

```
features/{feature_name}/
├── models/                  # Data models (JSON serializable)
├── providers/               # Riverpod state management
└── presentation/
    ├── screens/            # Full-page screens
    └── widgets/            # Feature-specific components
```

**Key Principles:**
- Features are independent and loosely coupled
- Shared code goes in `shared/` or `core/`
- Services are injected via Riverpod providers
- Models use `json_serializable` for (de)serialization

### State Management with Riverpod

This project uses **Riverpod Code Generation** (v2.6.1+):

```dart
// Example provider definition
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'auth_provider.g.dart';

@riverpod
class AuthNotifier extends _$AuthNotifier {
  @override
  Future<User?> build() async {
    // Initialize state
    return await _fetchCurrentUser();
  }

  Future<void> signIn(String email, String password) async {
    // Mutation logic
  }
}

// Usage in widgets
final user = ref.watch(authNotifierProvider);
```

**Conventions:**
- Use `@riverpod` annotation for code generation
- Providers go in `features/*/providers/`
- Run `dart run build_runner watch` during development
- Use `AsyncValue` for async operations (loading/error handling)
- Prefer `ref.watch()` in build methods, `ref.read()` in callbacks

### Supabase Backend Integration

**Initialization:**
```dart
// main.dart
await dotenv.load(fileName: 'assets/.env');
await SupabaseService.initialize();
```

**Environment Variables:**
- `assets/.env` contains `SUPABASE_URL` and `SUPABASE_ANON_KEY`
- Never commit `.env` with real credentials

**Key Tables:**

| Table              | Purpose             | Key Features                                           |
| ------------------ | ------------------- | ------------------------------------------------------ |
| `trainers`         | Trainer profiles    | Auth integration, name, email, profile_image_url       |
| `clients`          | Client records      | Goal tracking, biometrics, trainer relationship, email |
| `messages`         | Trainer-client chat | Tags, replies, 5-min edit window, image attachments    |
| `weight_records`   | Weight logs         | Message integration, auto goal tracking                |
| `meal_records`     | Meal logs           | Nutrition tracking, message-sourced records            |
| `exercise_records` | Exercise logs       | 9 exercise types, image attachments                    |

**Database Functions:**
- `check_goal_achievement(client_id, weight)` - Returns true if client reached target
- `calculate_achievement_rate(client_id, weight)` - Returns progress percentage (0-100)
- `can_edit_message(message_id)` - Validates 5-minute edit window

**Row Level Security (RLS):**
- Messages: Users can only view/send messages they're part of
- Edit: Only within 5 minutes of creation
- Trainers: before login (anon) only `id`, `name`, `profile_image_url` can be read (QR / invite-code registration); after login a trainer can read only its own row and a client only its trainer's row; only self can update/insert
- Clients: Users can only access their own records
- Records (`weight_records` / `meal_records` / `exercise_records`, phase 5.14): a client writes only its own rows. INSERT only `source = 'manual'` (weight also `healthkit`), no `message_id`, `recorded_at` from now − 31 days to now + 10 min (healthkit weight: now + 1 day; always send UTC, or omit it for the server time). UPDATE only the value columns and `recorded_at` of `manual` rows (weight also `healthkit`); DELETE only `manual` rows. Rejections are 42501 (HTTP 403) with fixed messages `RECORDS_*`

**Common Patterns:**
```dart
// Querying with Supabase
final records = await SupabaseService.client
  .from('weight_records')
  .select()
  .eq('client_id', clientId)
  .order('recorded_at', ascending: false)
  .limit(30);

// Real-time subscriptions
SupabaseService.client
  .from('messages')
  .stream(primaryKey: ['id'])
  .eq('receiver_id', userId)
  .listen((data) {
    // Handle new messages
  });
```

### Theme & Styling（FIT-CONNECT Design System）

UIは **Claude Design の「FIT-CONNECT Design System」**（再デザイン案「FIT-CONNECT モバイル 再デザイン案」）に準拠する。
デザイン上の正本は Claude Design 側（`DESIGN_SYSTEM.md` / `tokens/*.css`）、実装上の正本は `lib/core/theme/`。値が食い違ったら Claude Design 側を確認すること。

**Theme Configuration:**
- `core/theme/app_colors.dart` — 色。`AppColors.of(context)`（`AppColorsExtension`）でライト/ダークを解決
- `core/theme/app_text_styles.dart` — 文字の階層（`AppTextStyles.pageHeading(context)` など）
- `core/theme/app_spacing.dart` — 余白 `AppSpacing` / 角丸 `AppRadius` / サイズ `AppSizes` / 動き `AppMotion`
- `core/theme/app_theme.dart` — `AppTheme.lightTheme` / `AppTheme.darkTheme`（Material 3）
- `shared/widgets/fc/` — DS準拠の共通部品（`FcCard`, `FcButton`, `FcPageHeading`, `FcSectionTitle`, `FcListRow`, `FcSegmentedControl`, `FcSubTabs`, `FcChips`, `FcPill`, `FcStat`, `FcNum`, `FcLineChart`, `FcBars`, `FcWeekStrip`, `FcBottomNav`, `FcSkeleton`, `FcTextField`, `FcToggle` など）。新規UIはまずこれを使う

**Color Tokens（`AppColors.of(context).xxx`）:**

| Token | Light | Dark | 用途 |
| --- | --- | --- | --- |
| `background` | `#F2F2F7` | `#000000` | 画面背景 |
| `surface` | `#FFFFFF` | `#1C1C1E` | カード |
| `surfaceSecondary` | `#EDEDF2` | `#2B2B30` | 入力欄・セグメント等 |
| `textPrimary` | `#171719` | `#F5F5F7` | 本文・見出し |
| `textSecondary` | `#6C6C73` | `#ABABB3` | 補足 |
| `separator` | `#E2E2E7` | `#36363A` | 区切り線 |
| `accent` | `#17685D` | `#78D6B5` | 選択中・リンク |
| `actionFill` / `onAction` | `#17685D` / `#FFFFFF` | `#286353` / `#FFFFFF` | 主ボタン |
| `skeleton` | `#E6E6EB` | `#2B2B30` | 読み込み中 |
| `error` / `errorSurface` | `#C4271D` / `#FCEDEC` | `#FF7A70` / `#3A1C1A` | エラー |
| `warning` / `warningSurface` | `#8A5300` / `#FBF1E0` | `#FFC266` / `#3A2C14` | 注意 |
| `success` / `successSurface` | `#1F7A36` / `#E8F4EB` | `#6FD68A` / `#17301E` | 成功 |

- **再デザインした画面では静的定数（`AppColors.primary600` など）を使わない**（ダークに追従しないため）。静的定数は再デザイン対象外の画面（認証・オンボーディング等）向けの互換用
- ステータス色は必ず文字＋アイコンと併用する（色だけで意味を伝えない）

**Typography:** フォントはシステム標準（SF / Hiragino Sans）。`fontFamily` は指定しない。390px基準で
ページ見出し 32px/w500、セクション見出し 20px、本文 16px（行間1.5）、ボタン 15px/w500、補足 13px、キャプション 12px、ナビラベル 11px、数値 32〜34px/w500（等幅数字）。
OSの文字サイズ拡大に追従し、**拡大しても縮めない**（固定高さ・固定行数にせず積み直す）。

**Spacing / Radius / Size:**
- 間隔スケール 4 / 8 / 12 / 16 / 20 / 24 / 32 / 48（`AppSpacing.xs`〜`huge`）。数値の直書き禁止
- 画面左右 20px（幅360px未満は16px）、カード間 16px、カード内 20px、大見出しの後 24px
- 角丸: カード 23 / ボタン 24 / 入力 12 / ナビ 40 / 選択タブ 28 / セグメント 10
- タップ領域は最低 44px、主ボタン高さ 48px、アイコン 20px
- 押下時は 120ms で 0.98倍に縮小（reduce motion 時は無効）

**Design Rules（DSの方針）:**
- 薄いグレー背景＋不透明な白いカード。**枠線・影は使わない**（すりガラス＋影は下部ナビのみ）
- 青緑（accent）は**操作と選択中の表示だけ**に使う。記録の種類ごとの色分け（食事=オレンジ、睡眠=紫など）はせず、アイコンと言葉で区別する
- 情報の順序は色ではなく**文字の大きさと余白**で示す
- 使わないもの: 絵文字（アイコンと言葉に置き換え）、紙吹雪・ゴールドカード等の演出、達成率の％バー（「目標まで 2.6 kg」と表示）、オンライン表示、既読表示、数字入りバッジ（数字のない小さな点にする）、緑の濃淡カレンダー（記録日に単色の印）
- AIによる栄養推定は「推定」と明記する
- アイコンは Lucide Icons

**Usage:**
```dart
final c = AppColors.of(context);
FcCard(
  child: Text('今日の体重', style: AppTextStyles.sectionHeading(context)),
);
Container(
  color: c.surface,
  padding: const EdgeInsets.all(AppSpacing.cardPadding),
  child: Text('補足', style: AppTextStyles.supplement(context)),
);
```

## Important Conventions

### Code Generation

Always run code generation after modifying:
- Riverpod providers with `@riverpod` annotation
- Models with `@JsonSerializable()` annotation

```bash
dart run build_runner build --delete-conflicting-outputs
```

### Message-Based Records

The app supports creating records (weight, meal, exercise) from messages:

**Pattern:**
1. User sends message with tag (e.g., "#体重 65.5kg")
2. Backend parses tag and creates record
3. Record stores `source='message'` and `message_id` reference

**When implementing parsers:**
- Extract tags from message content
- Create corresponding records in database
- Link back to original message via `message_id`

### Direct Records（記録タブからの直接記録、フェーズ10.2）

- 記録タブの体重・食事・運動は、各タブの「〜を記録」からボトムシート（`lib/features/quick_record/`）で記録の表へ直接書く（`source='manual'`、`message_id` なし）
- 書き込みは `lib/shared/data/record_write.dart`（端末で決めた id・20 秒で時間切れ・主キーの重複〈23505〉は読み直して成功に・直せる列だけの更新）。DB 側のガードは 5.14（顧客が足せる行・直せる列・日時の範囲）
- 「トレーナーにも送る」をオンにしたときだけ、今までどおりタグ付きのメッセージで送る（サーバーが記録を作る。直接は書かない）
- 手入力の行だけ編集・削除できる。メッセージ・ヘルスケアからの行は読むだけ

### Offline Outbox（記録のシートの送信キュー、フェーズ10.4）

- 記録のシート（体重・食事・運動の作成・編集・削除）の保存は、まず端末のキュー（`lib/features/outbox/`）に書いてから送る（`RecordWriteService` → `outboxQueueProvider`・`outboxSenderProvider`）。5 秒（`recordQueueWait`）以内に届けば今までどおり、通信の失敗・返事が無いときはシートを閉じて「送信待ち」にし、アプリが前面にある間に送り直す。1 回ごとの書き込みは今までどおり `record_write.dart`
- キューはアカウントごとの JSON（`<application support>/outbox/<uid>.json`）。食事の写真はキューに入れるときに端末へコピーし（`outbox/<uid>/photos/`）、上げる先 `<uid>/<photoId>.jpg` もそのときに決める（送り直しても同じパス。ストレージの重複は成功として扱う）
- 二重を防ぐのは 10.2 と同じ（端末で決めた記録の id・23505 の読み直し）。「今」の作成は、1 回目は日時を送らず、2 回目からは押した時刻を `recorded_at` に送る。2 回目からの作成は前の試行で届いていたかもしれないので、INSERT のあとに値を UPDATE してから届いたとする
- 1 回でも送った作成に削除が来たら、キューの中で消し合わずに削除に置き換える（行は「削除を送信待ち」。届いていた行をサーバーに残さないため）
- 結果の分け方（`outbox_outcome.dart`）: 通信の失敗・時間切れ・5xx・トークンの更新の失敗はもう一度。42501・23514 などの 4xx・行が無い（PGRST116）は「送れなかった」。送れなかったものは黙って捨てず、記録のタブのダイアログで直すか消す。トークンの更新が拒まれると例外にならずに anon で送られるので、送る前と送ったあとにログイン中の uid が項目の uid と同じか確かめる
- 記録のタブは `weightOutboxOverlay`・`mealOutboxOverlay`・`exerciseOutboxOverlay`（`outbox_display.dart`）で送信待ちの行・ラベル・件数を重ねる。グラフ・集計・ホーム・記録の連続は届いてから。リマインダーは送信待ち（待ち・送信中）の今日の作成を記録済みに数える
- 手動のログアウト（`AuthNotifier.signOut()`）でそのアカウントのキューを消す。残ったセッションのサインアウト・期限切れでは残す
- 「トレーナーにも送る」とチャットはまだキューに通していない（10.4 の PR2）

### Goal Achievement Logic

Weight records automatically check for goal achievement:

**Trigger Flow:**
```
INSERT weight_record
  → check_goal_achievement() function
  → If achieved: UPDATE clients SET goal_achieved_at = NOW()
  → calculate_achievement_rate() for progress percentage
```

**Implementation Note:**
- Supports both weight loss (initial > target) and weight gain (initial < target)
- Achievement rate clamped to 0-100%
- Display progress using `fl_chart` package

### Firebase Push Notifications

**Setup:**
- `services/notification_service.dart` handles FCM initialization
- Foreground & background message handling
- Local notifications for foreground messages

**Implementation:**
```dart
await NotificationService.initialize();
NotificationService.onMessageReceived((message) {
  // Handle notification tap
});
```

### Platform-Specific Notes

**iOS:**
- Ensure Firebase configuration in `ios/Runner/GoogleService-Info.plist`
- Push notification entitlements required

**Android:**
- Firebase configuration in `android/app/google-services.json`
- Notification channels configured in `NotificationService`

**macOS:**
- Supabase runs fine on macOS for development
- Entitlements may need adjustment for production

## Development Status

**Completed:**
- Project structure and architecture
- Supabase schema (8 tables with RLS policies)
- Theme system (Material 3)
- Service layer (Supabase, Firebase)

**In Progress:**
- Feature implementation (models, providers, UI)
- Authentication flow with LINE integration
- Real-time messaging
- Record tracking interfaces

**Current State:**
The codebase is in the scaffolding phase. Directory structure is complete but most feature files await implementation. Focus on implementing one feature at a time following the established patterns.

**Development Rules:**
- .envは覗かないこと
- 実装に関しては`docs/IMPLEMENTATION_TASKS.md`を参照して実装すること、また進捗を随時更新すること
- UIの作成・更新を行った場合、該当するUIのプレビュー関数を作成すること

### UI Preview Functions (Flutter Widget Previewer)

Flutter 3.35+のWidget Previewer機能を使用してUI開発を行います。

**基本パターン:**
```dart
import 'package:flutter/widget_previews.dart';

// Widget/Screenファイルの末尾にプレビュー関数を追加

@Preview(name: 'WidgetName - State')
Widget previewWidgetNameState() {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    home: Scaffold(
      backgroundColor: const Color(0xFFF5F5F5),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: YourWidget(...),
        ),
      ),
    ),
  );
}
```

**Riverpodを使用するScreenの場合:**

Riverpodプロバイダーを使用するScreenはプロバイダーのオーバーライドが複雑なため、静的なヘルパーWidgetを作成してプレビューします。

```dart
// 静的プレビュー用ヘルパーWidget
class _PreviewComponentName extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    // プロバイダーを使わずにUIを再現
    return Container(...);
  }
}

@Preview(name: 'ScreenName - Static Preview')
Widget previewScreenNameStatic() {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    home: Scaffold(
      body: SafeArea(
        child: ListView(
          children: [
            _PreviewComponentA(),
            _PreviewComponentB(),
          ],
        ),
      ),
    ),
  );
}
```

**参考実装:** `lib/features/meal_records/presentation/screens/meal_record_screen.dart`

**プレビュー関数の命名規則:**
- `preview{WidgetName}{State}()` - 例: `previewMealCardBreakfast()`
- 複数の状態をプレビュー - Empty, Loading, WithData など

**プレビュー関数の機動コマンド:**
flutter widget-preview start

**Edge Functionの起動コマンド:**
supabase functions serve --no-verify-jwt

**Edge Functionのデプロイコマンド:**
supabase functions deploy parse-message-tags --no-verify-jwt

## Subagents（専門エージェント）

このプロジェクトには専門分野に特化したサブエージェント定義があります。

### 利用可能なサブエージェント

| エージェント         | ファイル                       | 用途                                  |
| -------------------- | ------------------------------ | ------------------------------------- |
| **Flutter UI Agent** | `.claude/agents/flutter-ui.md` | Widget/Screen作成、プレビュー関数生成 |
| **Supabase Agent**   | `.claude/agents/supabase.md`   | マイグレーション、Edge Functions、RLS |
| **Riverpod Agent**   | `.claude/agents/riverpod.md`   | Provider作成、状態管理パターン        |
| **Explore Agent**    | `.claude/agents/explore.md`    | コードベース調査・探索、実装箇所特定  |
| **Plan Agent**       | `.claude/agents/plan.md`       | 複雑なタスクの計画・設計、タスク分解  |

### 使用方法

各エージェントの詳細な指示は `.claude/agents/` ディレクトリ内のファイルを参照してください。

**Flutter UI Agent:**
- AppColors/AppThemeの使用ルール
- プレビュー関数の必須パターン
- Lucide Iconsの使用

**Supabase Agent:**
- マイグレーションファイルの命名規則
- Edge Function基本構造
- Database Function/Webhook設定

**Riverpod Agent:**
- コード生成パターン（@riverpod）
- Provider種類別の実装例
- 既存Provider一覧

**Explore Agent:**
- ファイル・コード検索パターン
- 依存関係調査方法
- 主要Provider一覧

**Plan Agent:**
- 実装計画の作成プロセス
- タスク分解の基準
- 担当エージェントの割り当て

### セッション継続

作業を再開するときは、まず以下を読むこと

- `docs/tasks/IMPLEMENTATION_TASKS.md` - 未着手タスクと進捗
- `docs/tasks/lessons.md` - 過去の失敗と学び

変更があった場合、上記を更新すること。