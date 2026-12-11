#!/usr/bin/env bash
#
# コンテナ / PAT 環境向けの認証設定（make auth）。
# git のグローバル設定を書き換えるため、SSH 鍵を使うローカル環境では実行しないこと。
#
#   - git@github.com: / ssh://git@github.com/ を https://github.com/ に読み替える
#   - https://github.com 限定の credential helper を登録する
#
# helper は実行のたびに環境変数からトークンを読むので、設定ファイルにトークンは残らない。
# グローバル設定なので、スクリプトだけでなくサブモジュール内で直接打つ git にも効く。
#
set -euo pipefail

if [[ -z "${GH_TOKEN:-${GITHUB_TOKEN:-${GITHUB_PERSONAL_ACCESS_TOKEN:-}}}" ]]; then
  echo "❌ GH_TOKEN / GITHUB_TOKEN / GITHUB_PERSONAL_ACCESS_TOKEN のいずれも設定されていません。" >&2
  exit 1
fi

key="url.https://github.com/.insteadOf"
git config --global --unset-all "$key" 2>/dev/null || true
git config --global --add "$key" "git@github.com:"
git config --global --add "$key" "ssh://git@github.com/"

# 先頭の空文字列は、github.com に対してだけ既存の helper を無効化する指定
key="credential.https://github.com.helper"
git config --global --unset-all "$key" 2>/dev/null || true
git config --global --add "$key" ""
# shellcheck disable=SC2016  # 変数は helper の実行時に展開させる
git config --global --add "$key" '!f() { test "$1" = get || return 0; t="${GH_TOKEN:-${GITHUB_TOKEN:-${GITHUB_PERSONAL_ACCESS_TOKEN:-}}}"; test -n "$t" || return 0; echo username=x-access-token; echo "password=$t"; }; f'

echo "✓ github.com への接続を HTTPS + 環境変数のトークンに設定しました（git グローバル設定）"
if [[ -z "${GH_TOKEN:-${GITHUB_TOKEN:-}}" ]]; then
  echo "  ⚠ gh CLI は GITHUB_PERSONAL_ACCESS_TOKEN を読みません。gh を使うには GH_TOKEN も設定してください。"
fi
