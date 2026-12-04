---
name: branch-status
description: 各サブモジュールが今どのブランチにいるかを一覧する
allowed-tools: Bash(make branch-status), Bash(make:*), Bash(./scripts/branch-status.sh), Bash(git -C:*)
---

各サブモジュールの現在ブランチを一覧します。

workspace は submodule のブランチ/コミットを追跡しない（`ignore = all`）ため、
`git status` では「どのリポがどの作業ブランチか」が見えません。これはそれを補う専用ビューです。

次を実行してください:

```bash
make branch-status
```

表示される内容:

- **REPO**: サブモジュール名
- **BRANCH**: 現在ブランチ（detached の場合は `DETACHED <sha>` と明示）
- **AHEAD/BEHIND**: upstream に対する先行/遅れコミット数
- **DIRTY**: 未コミット変更の有無

結果を見て、ユーザーが作業中のブランチや、既定ブランチのままのリポ、dirty なリポを簡潔に報告してください。
