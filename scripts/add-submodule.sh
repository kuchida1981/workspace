#!/usr/bin/env bash
#
# GitHub リポジトリを submodule として repos/ 配下に追加する（冪等）。
#
#   ./scripts/add-submodule.sh <owner/name | name> [<owner/name | name> ...]
#   make add REPO="dotfiles kuchida1981/zenn.dev"
#
# owner を省略すると gh の認証ユーザーを owner とみなす。
# 既定ブランチは GitHub から引いて .gitmodules の branch に記録し、
# ignore = all を付けて workspace が submodule のポインタを追跡しないようにする（理由は README 参照）。
#
# 必要なもの: gh CLI（認証済み）、git
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
# shellcheck source=scripts/_common.sh
source "$ROOT/scripts/_common.sh"

ws_setup_git_auth

if [[ $# -eq 0 ]]; then
  echo "使い方: make add REPO=\"owner/name [owner/name ...]\"（owner 省略時は自分）" >&2
  echo "        未登録の自分のリポジトリは make candidates で確認できます。" >&2
  exit 1
fi
if ! command -v gh >/dev/null 2>&1; then
  echo "❌ gh CLI が必要です。https://cli.github.com/" >&2
  exit 1
fi

me="$(gh api user -q .login)"
added=0; skipped=0; failed=0

for arg in "$@"; do
  [[ "$arg" == */* ]] && full="$arg" || full="${me}/${arg}"
  name="${full#*/}"
  path="repos/${name}"

  if [[ -f .gitmodules ]] && git config -f .gitmodules --get-regexp '\.path$' 2>/dev/null | grep -q " ${path}\$"; then
    echo "  ⏭️  ${full} は登録済み"
    skipped=$((skipped + 1)); continue
  fi
  if [[ -e "$path" ]]; then
    echo "  ⏭️  ${path} は既に存在（submodule 以外）→ 手動で確認を"
    skipped=$((skipped + 1)); continue
  fi

  # name<TAB>sshUrl<TAB>isEmpty<TAB>defaultBranch
  if ! info="$(gh repo view "$full" --json sshUrl,isEmpty,defaultBranchRef \
        --jq '[.sshUrl, (.isEmpty|tostring), (.defaultBranchRef.name // "main")] | @tsv' 2>/dev/null)"; then
    echo "  ❌ ${full} が見つからない（名前 / 権限を確認）"
    failed=$((failed + 1)); continue
  fi
  IFS=$'\t' read -r url is_empty branch <<< "$info"
  if [[ "$is_empty" == "true" ]]; then
    echo "  ⚠️  ${full} は空リポジトリのためスキップ"
    skipped=$((skipped + 1)); continue
  fi

  echo "  ➕ ${full} → ${path}（既定ブランチ: ${branch}）"
  git submodule add -b "$branch" --name "$name" "$url" "$path"
  git config -f .gitmodules "submodule.${name}.ignore" all
  added=$((added + 1))
done

git add .gitmodules 2>/dev/null || true
echo ""
echo "✅ 完了: 追加 ${added} 件 / スキップ ${skipped} 件 / 失敗 ${failed} 件"
(( added > 0 )) && echo "   変更を確認して commit してください: git status"
exit 0
