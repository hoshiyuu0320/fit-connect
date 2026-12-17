# CLAUDE.md — Pocket Buddy Monorepo

このディレクトリは Pocket Buddy プロジェクトの **モノレポ** ルートです。
Web (Next.js) と Mobile (Flutter) を **単一の Git リポジトリ** で管理しています（`hoshiyuu0320/pocket-buddy`）。

> 2026-04-26: 旧 `hoshiyuu0320/fit-connect-mobile` リポジトリを `git subtree` で取り込み、モノレポへ移行完了。
> 旧 mobile リポジトリは archive 化されています。

## プロジェクト構成

```
pocket-buddy/                 # ← Git ルート (hoshiyuu0320/pocket-buddy)
├── .git/                     # 単一の .git
├── .claude/                  # 統括用agents・skills
├── CLAUDE.md                 # ← このファイル（共通ルール）
├── supabase/                 # 共有Supabase設定（migrations / functions / config.toml）
├── docs/
│   └── tasks/                # 横断タスク・lessons・移行記録
├── pocket-buddy-studio/      # Trainer Web App (Next.js 15)
│   ├── CLAUDE.md             # Web固有の設定・ルール
│   ├── .claude/              # Web固有のagents
│   └── docs/                 # Web固有のドキュメント
└── pocket-buddy-app/         # Client Mobile App (Flutter)
    ├── CLAUDE.md             # Mobile固有の設定・ルール
    ├── .claude/              # Mobile固有のagents
    └── docs/                 # Mobile固有のドキュメント
```

## 共通ルール

### Git

- **モノレポの単一 Git リポジトリ**で Web/Mobile を一括管理。コミット・プッシュは常にルートから実行
- 運用ブランチは `main`（本番）と `develop/<version>`（開発）の2系統。現在の開発ブランチは **`develop/1.0.0`**
- git push前にコミットを1つにまとめる（squash）。`git rebase -i` ではなく `git reset --soft` + 再コミットで実施
- `.env` ファイルは参照しないこと
- **新規機能追加・バグ修正時は必ず作業ブランチを作成**してから実装を開始すること
  - ブランチ命名規則: `feature/<機能名>` または `fix/<バグ内容>`
  - 作業ブランチは `develop/<version>` から切り、PR は `develop/<version>` に向けてマージする
  - リリース時に `develop/<version>` を `main` へマージ
  - `main` / `develop/<version>` ブランチで直接作業しないこと

### Supabase（共有バックエンド）

Web/Mobile は **同じ Supabase プロジェクト**を共有しています。

- 設定一元化: ルート直下の `supabase/`（`migrations/`、`functions/`、`config.toml`）が真の所在
- ローカル CLI 操作（`supabase start`、`supabase db push` 等）は **ルート pocket-buddy/ から** 実行
- DBスキーマの変更は**両プロジェクトへの影響を必ず確認**すること
- Web側の型定義: `pocket-buddy-studio/src/types/`
- Mobile側のモデル: `pocket-buddy-app/lib/shared/models/`
- スキーマ変更時は**両方の型/モデルを更新**すること

### 実装タスク管理

- **ドキュメント・タスクリストは全て `docs/tasks/` 配下に配置する**
- 横断タスク（新機能）: `docs/tasks/IMPLEMENTATION_TASKS.md`
- Web固有: `pocket-buddy-studio/docs/tasks/IMPLEMENTATION_TASKS.md`
- Mobile固有: `pocket-buddy-app/docs/tasks/IMPLEMENTATION_TASKS.md`
- 実装の進捗は随時更新すること

## Technology Stack

| 項目      | Web (pocket-buddy-studio)       | Mobile (pocket-buddy-app) |
| --------- | ----------------------- | --------------------------- |
| Framework | Next.js 15 (App Router) | Flutter                     |
| Language  | TypeScript              | Dart                        |
| State     | Zustand                 | Riverpod                    |
| UI        | Tailwind CSS + Radix UI | Material 3 + AppColors      |
| Backend   | Supabase (共有)         | Supabase (共有)             |
| Auth      | Supabase Auth           | Supabase Auth               |

## エージェント委託

### 統括エージェント（親 .claude/agents/）
| エージェント | 用途                                 |
| ------------ | ------------------------------------ |
| explore      | 両プロジェクト横断のコードベース調査 |
| plan         | プロジェクト横断の実装計画           |
| supabase     | 共有バックエンドの管理               |

### Web固有エージェント（pocket-buddy-studio/.claude/agents/）
| エージェント | 用途               |
| ------------ | ------------------ |
| nextjs-ui    | Page/Component作成 |
| zustand      | Store作成・管理    |

### Mobile固有エージェント（pocket-buddy-app/.claude/agents/）
| エージェント | 用途               |
| ------------ | ------------------ |
| flutter-ui   | Widget/Screen作成  |
| riverpod     | Provider作成・管理 |

### 共通スキル（親 .claude/skills/）
| スキル          | 用途                                        |
| --------------- | ------------------------------------------- |
| chrome-web-qa   | Web側コード変更後の内蔵ブラウザでの動作確認（テストログイン） |
| ios-simulator-qa| Mobile側コード変更後の iOS Simulator 動作確認 |
| android-emulator-qa | Mobile側コード変更後の Android Emulator 動作確認（adb） |
| ui-ux-pro-max   | UI実装前のデザインシステム生成              |

## Design Tokens — Web (pocket-buddy-studio) 用

> **注意:** 以下のデザイントークンは **pocket-buddy-studio（Trainer Web App）** 向けに策定されたものです。
> Mobile（pocket-buddy-app）には別途デザイン方針を定義してください。

- Concept: Modern, Sophisticated, Gender-neutral Fitness Management Tool
- Typography (JP): 'Noto Sans JP', sans-serif
- Border-radius: 6px（丸すぎない、尖りすぎないプロフェッショナルなカーブ）

### UI/UX Anti-Patterns — Web (pocket-buddy-studio) 用
- AI特有の安っぽいグラデーション禁止
- 意味のない濃いドロップシャドウ禁止
- ボタンやカードの角を丸めすぎない（max 8px）
- 彩度が高すぎる原色はステータス以外で使用禁止
- 要素の詰め込みすぎ禁止、十分な余白を確保

## Role: Manager & Agent Orchestrator

**あなたはマネージャーであり、Agentオーケストレーターです。**

1. **実装は絶対に自分で行わない** — 全ての実装はSubagentに委託
2. **タスクの超細分化** — 1サブタスク = 1ファイル or 1機能
3. **プロジェクト横断の影響を常に意識** — 特にSupabaseスキーマ変更時

### UI実装時のデザインスキル運用

UIサブエージェント（`nextjs-ui` / `flutter-ui`）は `Skill` ツールを持たないため、
**マネージャーが `ui-ux-pro-max` スキルを先に実行し、結果をサブエージェントへのコンテキストとして渡す**こと。

```
ワークフロー:
1. マネージャーが ui-ux-pro-max スキルを実行（デザインシステム生成）
2. 得られたスタイル・カラー・タイポグラフィ等の指示を委託プロンプトに含める
3. UIサブエージェントはその指示に従って実装
```

### 実装後の自動QA

サブエージェントによるコード変更が完了したら、**必ず対応するQAスキルを実行**すること:

- **pocket-buddy-studio（Web）のコード変更後** → `chrome-web-qa` スキルを実行（内蔵ブラウザで動作確認）
- **pocket-buddy-app（Mobile）のコード変更後** → iOS は `ios-simulator-qa`、Android は `android-emulator-qa` スキルを実行
  - Mobile の動作確認は常に `dev_login.json` 付きビルドで行う（`pocket-buddy-app/` で `fvm flutter run -d <device> --dart-define-from-file=dev_login.json`）

ユーザーから「確認不要」「スキップして」と指示された場合を除き、実装完了報告前に必ずQAを通すこと。

### セッション継続

作業を再開するときは、まず以下を読むこと

- `docs/tasks/IMPLEMENTATION_TASKS.md` - 未着手タスクと進捗
- `docs/tasks/lessons.md` - 過去の失敗と学び

変更があった場合、上記を更新すること。
