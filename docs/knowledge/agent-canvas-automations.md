# Agent Canvas オートメーション（自動 PR レビュー・メンション応答）

- 対象リポ: `workspace` 自身および `.gitmodules` で管理する全リポジトリ
- 記録日: 2026-12-10

## 要点

Agent Canvas の Automations サービス上で、以下の 2 つの常駐ポーリングが動いています。

1. **自動 PR レビュー**（`GitHub PR Reviewer (workspace repos)`）: 新規の non-draft PR を検出してコードレビュー会話を自動起動する。
2. **メンション応答**（`GitHub Monitor (workspace repos)`）: Issue / PR コメント内の `!openhands` トリガーを検出し、Agent Canvas で実装・調査などのアクションを起動・再開する。

どちらも `kuchida1981/workspace` 自身と、GitHub 上の [.gitmodules](../../.gitmodules) に登録されている全リポジトリを動的に対象とします。

## 背景

複数リポジトリを横断して開発する中で、各リポジトリ個別に CI や Webhook を設定しなくても、`workspace` で管理しているリポジトリ群に対して一貫した自動レビューとエージェント呼び出しを行えるようにするためです。

ローカルの Agent Canvas 環境は外部から直接 Webhook を受けられないため、どちらのオートメーションも GitHub REST API を使った **cron ポーリング方式** で実装されています。

## 仕組みと挙動

### 1. 対象リポジトリの動的解決

両オートメーションは実行時に GitHub API で `kuchida1981/workspace` の `.gitmodules` を取得し、`url = ...` に記載された GitHub リポジトリ（`owner/repo`）と `kuchida1981/workspace` 自身を対象リストとして組み立てます。

- **反映タイミング**: `make add` 等で `.gitmodules` を更新し、`kuchida1981/workspace` の `master` ブランチへ **commit & push した時点**で次のポーリングから自動反映されます（サブモジュールを削除・push した場合は自動で対象外になります）。
- **フォールバック**: GitHub API からの `.gitmodules` 取得に失敗した場合は、KV ストアに保存された直近の成功リスト（なければ内蔵の初期リスト）へフォールバックします。

### 2. 自動 PR レビュー（`GitHub PR Reviewer (workspace repos)`）

- **スケジュール**: 5 分ごと（`*/5 * * * *` / `Asia/Tokyo`）
- **対象条件**: open 状態の non-draft PR（1 回の実行あたり最大 2 件まで新規起動）
- **挙動**:
  - 新規 PR がない間は LLM トークンを消費しません。
  - 新規 PR を検出すると head コミットを取得し、Antigravity（`antigravity-cli`）のレビュー会話を起動してレビューを実行します。
  - 既読状態は KV ストア（`github_pr_reviewer_state_v1`）に保持されます。
  - 新しく追加されたリポジトリの初回実行時は、その時点で既に open な PR をベースラインとして記録するだけにとどめ、過去の PR へ一斉にレビューが走るのを防いでいます。

### 3. メンション付きコメントによるアクション（`GitHub Monitor (workspace repos)`）

- **スケジュール**: 毎分（`* * * * *` / `UTC`）
- **トリガー**: Issue / PR のコメント（`issue_comment`）に含まれる `!openhands`（大文字・小文字区別なし。GitHub 上に実在する `OpenHands` Organization への `@` メンションリンク化を避けるため `!openhands` を使用）
- **許可された実行者**: デフォルトでは `GITHUB_PERSONAL_ACCESS_TOKEN` 所有者など許可リスト内のユーザーによるコメントのみ反応します。
- **挙動**:
  - トリガーを検出すると Agent Canvas 上で OpenHands 会話を起動（同一 Issue / PR で既存の会話があれば再開）し、会話リンク（`https://agent-canvas-tp4g6n.tailea696c.ts.net/conversations/<id>`）付きの受付コメントを投稿します。処理完了後に結果をコメントへ投稿します。
  - 新しく追加されたリポジトリの初回ポーリングは、直近 70 秒より後のコメントのみを対象とします。

## 運用上の注意

- **ローカル未 push の変更は反映されない**: `.gitmodules` の参照先は GitHub 上のデフォルトブランチ（`master`）です。`make add` 後は push してください。
- **プライベートリポジトリ**: 認証には Agent Canvas に登録された `GITHUB_PERSONAL_ACCESS_TOKEN` を使用します。トークンに参照・コメント権限がないリポジトリはポーリング時にエラーとなりスキップされます。
- **実行タイムアウト**: 毎分実行の `GitHub Monitor` はタイムアウトが 55 秒に設定されています。管理リポジトリ数が大幅に増えた場合は、タイムアウト値や実行間隔の見直しを検討してください。
