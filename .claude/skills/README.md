# スキル

この workspace で使うスキルを置きます。`.claude/skills/<name>/SKILL.md` の形で追加すると、
Claude Code は直接、agy は `.agents/skills.json` 経由で読み込み、どちらでも `/<name>` で呼べます。
`SKILL.md` の先頭には `name` と `description` の frontmatter が必要です。

| スキル | 内容 |
|---|---|
| `start` | 作業開始（サブモジュール最新化 + ブリーフィング） |
| `sync` | 全サブモジュールを最新化する |
| `reset` | 全サブモジュールを既定ブランチの最新へ戻す |
| `branch-status` | 各サブモジュールのブランチ状況を一覧する |
