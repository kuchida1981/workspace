# コンテナでの git 認証は `make auth` で永続化する

- 対象リポ: `workspace` 自身
- 記録日: 2026-12-11

## 要点

SSH 鍵のないコンテナでは、`make auth`（`scripts/setup-auth.sh`）で git のグローバル設定を書き換える。

## 背景

`make init` などのスクリプト内で `GIT_CONFIG_*` を export する方式は、プロセスが終わると設定が消える。
サブモジュールの `origin` には SSH URL が保存されるため、その後にエージェントが直接打つ `git push` には認証が効かない。

## 注意

- テストは `GIT_CONFIG_GLOBAL` を差し替えて実行する。実行者の `~/.gitconfig` に `insteadOf` があると結果が変わる。
- `if ( ... )` の中では `set -e` が無効になる。テストランナーは subshell を条件式の外で実行する。
