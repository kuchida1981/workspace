# workspace — エージェント共通ルール

このリポジトリは個人用の AI エージェント開発環境です（Claude Code と Antigravity CLI `agy` の両方で使う）。
このファイルが共通ルールの正本で、`CLAUDE.md` は `@AGENTS.md` でこれを読み込むだけにしている。
自分のリポジトリを `repos/` 配下に git submodule として束ねたハブであり、ここをルートに複数リポを横断して作業します。
考え方は [docs/CONCEPT.md](docs/CONCEPT.md) を参照。

## コンテナ環境（Agent Canvas 等）の認証

SSH 鍵がなく、環境変数 `GITHUB_PERSONAL_ACCESS_TOKEN` がある環境だけが対象です。
SSH 鍵を使うローカル環境では、どちらも行わないでください。

- 最初の git 操作の前に `git config --global --get-all credential.https://github.com.helper` を実行し、
  何も出なければ `make auth` を実行する（コンテナを作り直すと設定は消える）。
- `gh` は `GITHUB_PERSONAL_ACCESS_TOKEN` を読まないので、
  `GH_TOKEN="$GITHUB_PERSONAL_ACCESS_TOKEN" gh ...` の形で実行する。トークンの値は出力しない。

## 作業開始前にサブモジュールを最新化する

調査・実装に着手する前に、まず最新化してください（ユーザーがスキップを指示した場合を除く）。

```bash
make sync
```

エージェント上では `/sync`（最新化のみ）または `/start`（最新化 + ブリーフィング）を使う。

`make sync` の規則は「**リモートで生きているブランチなら ff で追従、死んでいれば最新の既定ブランチへ**」:

- 未コミット変更があるサブモジュールは触らずスキップ（警告のみ）
- 現在ブランチが origin に在る → ff-only で追従（分岐時は警告のみ。親ブランチより遅れていれば警告）
- 現在ブランチが origin に無い → マージ先が分かればマージ先へ、分からなければ既定ブランチへ切り替えて最新化
- detached HEAD → 既定ブランチへ切り替えて最新化

ユーザーから「XX ブランチから始めて」と指定があれば、対象サブモジュールで先にそのブランチへ
checkout してから `make sync` する。全リポを既定ブランチへ戻したいときは `make reset`（`/reset`）。

## 作業の進め方

- このルートは **ハブ**。実装・テストは該当サブモジュール（`repos/<name>/`）の中で行い、
  そのリポの AGENTS.md / CLAUDE.md / README の規約に従う。
- **編集に着手する前に、対象サブモジュールで作業ブランチを切る / 現在ブランチを確認する。**
  一覧は `make status`（`/branch-status`）。既定ブランチへ直接コミットしない
  （そのリポの運用が既定ブランチへの直接コミットなら、それに従う）。
- **消えてほしくない作業は push しておく。** 未 push でクリーンな作業ブランチは、次の `make sync` で
  既定ブランチへ切り替えられる（ブランチは残る）。
- 複数リポにまたがる変更は、リポごとに分けてコミット・PR を作る。
- PR のマージはユーザーが判断する。明示的に頼まれたときだけ `gh pr merge` する。
- 未登録のリポを触りたいときは `make add REPO=<name>` で追加を提案する。
- `~/projects/<name>` にも同じリポの clone があり、個別作業用にそのまま残している。
  workspace のセッションでは `repos/` 側を使う。2 つの clone は独立しているので、片方の未 push の変更は
  もう片方に見えない。ユーザーが「~/projects 側で作業中」と言ったら、そちらの状態を確認する。

## workspace は submodule のブランチ・コミットを追跡しない

`.gitmodules` の全 submodule に `ignore = all` を付けている。

- サブモジュール内でコミット・push しても、workspace 側の `git status` には何も出ない。
  submodule のポインタを workspace に commit しない。
- workspace が commit するのは `AGENTS.md`・`CLAUDE.md`・`.claude/`・`.agents/`・`docs/`・`scripts/`・`tests/`・`.github/`・`Makefile`・`README.md`・`.gitmodules`
  （リポの追加 / 削除）だけ。

## ナレッジ / スキル

- コードから読み取れない知見（リポ間の連携、落とし穴、設計判断の背景、ユーザーとのやりとりで分かったこと）を
  得たら、指示を待たず [docs/knowledge/](docs/knowledge/) に追記する。
  テンプレートは [_template.md](docs/knowledge/_template.md)、追加時は [README.md](docs/knowledge/README.md) の索引も更新する。
- 繰り返し使う手順は `.claude/skills/<name>/SKILL.md` へのスキル化を提案する。
  Claude Code はここを直接読み、agy は `.agents/skills.json` 経由で同じフォルダを読む。
  スラッシュコマンドもスキルとして作る（`.claude/commands/` は agy が読まないので使わない）。
- ルールを足すときは `AGENTS.md` に書く（`CLAUDE.md` には書かない）。
- 各ツールの個人メモリ（`~/.claude`、`~/.gemini`）はマシンとツールに閉じるので、どのマシンでも使いたい知見はこのリポにコミットする。

## 秘匿情報

- API キー・トークンはコミットしない。`.claude/settings.local.json` や `.env`（gitignore 済み）に置く。
- `.mcp.json` を追加する場合は、設定ファイル自体に秘密情報を持たないサーバーだけにする。
