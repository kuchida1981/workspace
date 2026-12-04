# workspace

個人用の **Claude Code 開発環境** です。
自分の GitHub リポジトリを `repos/` 配下に **git submodule** として束ね、
このディレクトリをルートに Claude Code を起動して作業します。

## なにを解決するのか

- 🔗 **横断作業**: 複数のリポジトリを 1 つのルートから横断して開発・調査できる
- 🧩 **共通のコマンド / スキル**: よく使う手順を `.claude/` に置き、どのリポの作業でも使える
- 🧠 **ナレッジの蓄積**: コードから読み取れない知見を [docs/knowledge/](docs/knowledge/) に貯める
- 💻 **環境の再現**: 別のマシンでも clone して `make init` すれば同じ環境になる

考え方は [docs/CONCEPT.md](docs/CONCEPT.md) を参照してください。

## セットアップ

```bash
git clone git@github.com:kuchida1981/workspace.git
cd workspace
make init     # 全サブモジュールを取得し、既定ブランチの最新に乗せる
claude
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
/start <やりたいこと>   # Claude Code 上で: 最新化 + ブリーフィング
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

### 1 サイクルの流れ

1. `/start <やりたいこと>` で最新化
2. 対象リポ（`repos/<name>`）で作業ブランチを切る
3. 実装・コミット・push・PR
4. マージ後に `/sync` すると、マージ済みブランチから既定ブランチへ自動で戻る

**消えてほしくない作業は push しておきます。** sync は origin にあるブランチを「生きている」とみなすため、
未 push のクリーンな作業ブランチは次の sync で既定ブランチへ切り替えられます（ブランチ自体は残ります）。

## submodule のポインタを追跡しない理由

`.gitmodules` の全 submodule に `ignore = all` を付けています。

- 各リポで作業するたびに workspace 側の `git status` に差分が出るノイズを避ける
- ポインタを commit して、別マシンで意図しないコミットに戻されるのを防ぐ

workspace が commit するのは **`.claude/`・docs・scripts・`.gitmodules`（リポの追加 / 削除）だけ** です。
普通の clone を gitignore する方式にしないのは、エディタの全文検索から外れて横断作業がしにくくなるためです。

## ディレクトリ構成

```
.
├── CLAUDE.md            # Claude Code 向けの共通ルール
├── Makefile
├── .claude/
│   ├── commands/        # /start /sync /reset /branch-status
│   ├── skills/          # 自作スキル
│   └── settings.json    # 共有設定（個人・秘匿設定は settings.local.json、gitignore 済み）
├── docs/
│   ├── CONCEPT.md
│   └── knowledge/       # ナレッジ
├── scripts/             # make から呼ぶスクリプト
└── repos/               # submodule 置き場
```
