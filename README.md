# workspace

個人用の **AI エージェント開発環境** です。Claude Code と Antigravity CLI（`agy`）のどちらでも使えます。
自分の GitHub リポジトリを `repos/` 配下に **git submodule** として束ね、
このディレクトリをルートにエージェントを起動して作業します。

## なにを解決するのか

- 🔗 **横断作業**: 複数のリポジトリを 1 つのルートから横断して開発・調査できる
- 🧩 **共通のコマンド / スキル**: よく使う手順をスキルにして、どのリポの作業でも、どちらのツールからでも使える
- 🧠 **ナレッジの蓄積**: コードから読み取れない知見を [docs/knowledge/](docs/knowledge/) に貯める
- 💻 **環境の再現**: 別のマシンでも clone して `make init` すれば同じ環境になる

考え方は [docs/CONCEPT.md](docs/CONCEPT.md) を参照してください。

## セットアップ

```bash
git clone git@github.com:kuchida1981/workspace.git
cd workspace
make init     # 全サブモジュールを取得し、既定ブランチの最新に乗せる
claude        # または agy
```

利用可能なタスクは `make` で一覧できます。

## リポジトリの追加

```bash
make candidates                          # 自分のリポジトリのうち未登録のものを一覧
make add REPO="dotfiles zenn.dev"        # owner 省略時は自分
make add REPO="someone/some-repo"        # 他人のリポも可
git commit -m "chore: add dotfiles, zenn.dev"
```

追加したリポは `repos/<name>` に置かれます。

### 外すとき

```bash
git submodule deinit -f repos/<name>
git rm -f repos/<name>
rm -rf .git/modules/<name>
```

## 日々の使い方

作業を始める前にサブモジュールを最新化します。

```bash
/start <やりたいこと>   # Claude Code / agy 上で: 最新化 + ブリーフィング
/sync                  # 最新化のみ
make sync              # シェルから
```

`make sync` の規則は「**リモートで生きているブランチなら ff で追従、死んでいれば最新の既定ブランチへ**」です。

| サブモジュールの状態 | sync の挙動 |
|---|---|
| 未コミット変更あり | 触らずスキップ（作業を壊さない） |
| ブランチ上・`origin` に同名あり | fast-forward のみで追従。分岐していたら警告のみ |
| ブランチ上・`origin` に同名なし（マージ済み・未 push） | マージ先が分かればマージ先へ、分からなければ既定ブランチへ切り替えて最新化 |
| detached HEAD | 既定ブランチへ乗せて最新化 |

作業ブランチが親ブランチより遅れているときは警告を出します（merge / rebase は自動でしません）。

その他のコマンド:

| コマンド | 内容 |
|---|---|
| `make status` / `/branch-status` | 各リポのブランチ・ahead/behind・dirty を一覧 |
| `make reset` / `/reset` | 全リポを既定ブランチの最新へ戻す（未コミット変更は stash に退避） |
| `make test` | `scripts/` の動作テストを実行 |

### コンテナ / PAT 環境（Agent Canvas 等）での利用

`.gitmodules` は SSH URL（`git@github.com:...`）で管理しています。SSH 鍵のない環境では、最初に一度だけ次を実行します。

```bash
make auth   # GH_TOKEN / GITHUB_TOKEN / GITHUB_PERSONAL_ACCESS_TOKEN のいずれかが必要
make init
```

- git のグローバル設定に、HTTPS への読み替えと `https://github.com` 限定の credential helper を書きます。サブモジュール内で直接打つ `git push` などにも効きます。
- トークンは設定ファイルに保存せず、git の実行のたびに環境変数から読みます。
- `gh` CLI は `GITHUB_PERSONAL_ACCESS_TOKEN` を読まないので、`gh` を使う場合は `GH_TOKEN` も設定してください。
- グローバル設定が作り直される環境では、作り直すたびに実行が必要です。
- **SSH 鍵を使うローカル環境では実行しないでください**（以後の接続が HTTPS に切り替わります）。

### 1 サイクルの流れ

1. `/start <やりたいこと>` で最新化
2. 対象リポ（`repos/<name>`）で作業ブランチを切る
3. 実装・コミット・push・PR
4. マージ後に `/sync` すると、マージ済みブランチから既定ブランチへ自動で戻る

**消えてほしくない作業は push しておきます。** sync は origin にあるブランチを「生きている」とみなすため、
未 push のクリーンな作業ブランチは次の sync で既定ブランチへ切り替えられます（ブランチ自体は残ります）。

## Claude Code と agy の両対応

どちらのツールでも同じルールとスキルが効くように、設定を 1 か所にまとめています。

| 対象 | 置き場所（正本） | Claude Code | agy |
|---|---|---|---|
| ルール | `AGENTS.md` | `CLAUDE.md` の `@AGENTS.md` で読み込む | `AGENTS.md` を直接読む |
| スキル / スラッシュコマンド | `.claude/skills/<name>/SKILL.md` | 直接読む | `.agents/skills.json` 経由で読む |

- ルールは `AGENTS.md` に書きます（`CLAUDE.md` には書きません）。
- スラッシュコマンドもスキルとして作ります。`.claude/commands/` は agy が読まないので使いません。
- どちらのツールも、workspace のルートで起動してください。agy はリポジトリのルートより上を探さないので、
  `repos/<name>` の中で起動すると、workspace の `AGENTS.md` とスキルは読まれません。
- 権限設定（`.claude/settings.json`）と MCP 設定は、ツールごとに別です。

## Agent Canvas オートメーション

`workspace` 自身および [.gitmodules](.gitmodules) に登録されている全リポジトリを対象に、Agent Canvas 上で以下の 2 つのオートメーションが稼働しています。

- **自動 PR レビュー**: 5 分ごとに新規の non-draft PR を検出し、コードレビューを自動実行します。
- **メンション応答（`!openhands`）**: Issue / PR コメントで `!openhands` と書くと、Agent Canvas が会話を起動・再開してアクションを実行します。

`.gitmodules` の変更は `master` へ push すると自動で対象に反映されます。詳細は [docs/knowledge/agent-canvas-automations.md](docs/knowledge/agent-canvas-automations.md) を参照してください。

## submodule のポインタを追跡しない理由

`.gitmodules` の全 submodule に `ignore = all` を付けています。

- 各リポで作業するたびに workspace 側の `git status` に差分が出るノイズを避ける
- ポインタを commit して、別マシンで意図しないコミットに戻されるのを防ぐ

workspace が commit するのは **ルール・`.claude/`・`.agents/`・docs・scripts・`.gitmodules`（リポの追加 / 削除）だけ** です。
普通の clone を gitignore する方式にしないのは、エディタの全文検索から外れて横断作業がしにくくなるためです。

## ディレクトリ構成

```
.
├── AGENTS.md            # 共通ルールの正本（agy はこれを読む）
├── CLAUDE.md            # @AGENTS.md を読み込むだけ（Claude Code 用）
├── Makefile
├── .agents/
│   └── skills.json      # agy に .claude/skills を読ませる設定
├── .claude/
│   ├── skills/          # スキル（/start /sync /reset /branch-status など）
│   └── settings.json    # 共有設定（個人・秘匿設定は settings.local.json、gitignore 済み）
├── docs/
│   ├── CONCEPT.md
│   └── knowledge/       # ナレッジ
├── scripts/             # make から呼ぶスクリプト
├── tests/               # スクリプトのテスト
└── repos/               # submodule 置き場
```
