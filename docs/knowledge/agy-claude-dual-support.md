# Claude Code と agy の両方で同じルール・スキルを効かせる

- 対象リポ: workspace 自身
- 記録日: 2026-12-04（agy 1.5.23 で確認）

## 要点

agy は `CLAUDE.md` と `.claude/commands/` を読まない。ルールは `AGENTS.md` を正本にして `CLAUDE.md` から
`@AGENTS.md` で読み込み、コマンドはスキル（`.claude/skills/<name>/SKILL.md`）にして `.agents/skills.json` で
agy にも読ませる。

## 背景

- agy が workspace で探すのは `AGENTS.md` / `GEMINI.md`、`.agents/`（`.agent/` なども可）の
  `rules/`・`skills/`・`skills.json`。カレントディレクトリからリポジトリのルート（`.git` のある場所）まで遡る。
- スキルは agy でも `/<name>` で明示的に呼べる。`description` は自動で使うかの判断にも使われる。
- `skills.json` の `entries[].path` は、リポジトリのルートからの相対パスで書ける。workspace の外や
  シンボリックリンクの先は、安全のため読まれない。
- 正式な仕様は agy の組み込みスキル `agy-customizations`
  （`~/.gemini/antigravity-cli/builtin/skills/agy-customizations/`）にある。

## 落とし穴

- `repos/<name>` は各自 `.git` を持つ別リポジトリなので、その中で agy を起動すると遡りがそこで止まり、
  workspace の `AGENTS.md` とスキルが読まれない。どちらのツールも workspace のルートで起動する。
- スキルの `allowed-tools` は Claude Code 用の frontmatter。agy は無視する。
- `$ARGUMENTS` は Claude Code では置き換えられるが、agy で置き換えられるかは未確認。スキル本文は、
  置き換えられなくても意味が通る書き方にする。

## 確かめ方

workspace のルートで次を実行し、`AGENTS.md` と `start` / `sync` / `reset` / `branch-status` が出ればよい。

```bash
agy -p "ツールを使わずに、読み込まれているワークスペースのルールのパスと skill の名前を列挙して"
```
