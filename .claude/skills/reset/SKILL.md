---
name: reset
description: 全サブモジュールを既定ブランチの最新へ戻す（作業ブランチに関係なく。未コミット変更は stash に退避）
allowed-tools: Bash(make reset), Bash(make:*), Bash(git -C:*), Bash(git status:*), Bash(git stash:*)
---

workspace の全サブモジュールを、現在いるブランチに関係なく
**既定ブランチの最新**へ戻します。
「作業中のブランチがあっても、一旦全リポをまっさらな状態にして始めたい」ときに使います。

`/sync` との違い: sync は生きている作業ブランチを維持して ff で追従しますが、
reset は全リポを既定ブランチへ切り替えます。

- 未コミットの変更は **stash に退避**してから移動します（捨てません）。
  復帰は対象リポで `git switch <元ブランチ> && git stash pop`
- ローカルブランチ自体は消えません（checkout し直せば戻れます）
- submodule ポインタは動かさず、workspace 側の `git status` には差分が出ません（`ignore = all`）

次を実行してください:

```bash
make reset
```

実行後、以下を簡潔に報告してください:

- 既定ブランチへ切り替えたサブモジュール — 元ブランチ名も添えて
- **stash へ退避した変更があるサブモジュール（あれば）** — 復帰方法
  （`git switch <元ブランチ> && git stash pop`）も添える
- 切り替え/ff できず警告になったサブモジュール（あれば）— 手動対応が必要
- 取得（fetch）に失敗したサブモジュールがあればその名前
