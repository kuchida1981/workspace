#!/usr/bin/env bash
#
# 自分（gh の認証ユーザー）が持つリポジトリのうち、まだ submodule になっていないものを一覧する。
# archived・fork・空リポジトリは除く。追加は make add REPO=... で行う。
#
#   ./scripts/candidates.sh [owner]
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

owner="${1:-$(gh api user -q .login)}"
registered="$(git config -f .gitmodules --get-regexp '\.url$' 2>/dev/null | awk '{print $2}' || true)"
# workspace 自身も候補から外す
registered+=$'\n'"$(git remote get-url origin 2>/dev/null || true)"

printf '%-40s %-12s %s\n' "REPO" "PUSHED" "DESCRIPTION"
printf '%-40s %-12s %s\n' "----" "------" "-----------"
gh repo list "$owner" --limit 500 --no-archived --source \
    --json name,sshUrl,isEmpty,pushedAt,description \
    --jq '.[] | select(.isEmpty|not) | [.name, .sshUrl, (.pushedAt[0:10]), (.description // "")] | @tsv' \
  | sort -t$'\t' -k3 -r \
  | while IFS=$'\t' read -r name url pushed desc; do
      grep -qxF "$url" <<< "$registered" && continue
      printf '%-40s %-12s %s\n' "$name" "$pushed" "${desc:0:60}"
    done
