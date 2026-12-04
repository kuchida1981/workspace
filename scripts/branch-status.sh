#!/usr/bin/env bash
#
# 各サブモジュールが今どのブランチにいるかを一覧する。
#
#   ./scripts/branch-status.sh
#
# workspace は submodule のブランチ/コミットを追跡しない（.gitmodules の ignore=all）。
# そのため `git status` や `git submodule status` では「誰がどの作業ブランチか」が
# 見えない。開発中に把握するための専用ビュー。
#
#   表示: REPO / BRANCH(detached 明示) / AHEAD-BEHIND(upstream 比) / DIRTY
#
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
# shellcheck source=scripts/_common.sh
source "$ROOT/scripts/_common.sh"

red=$'\033[31m'; grn=$'\033[32m'; ylw=$'\033[33m'; dim=$'\033[2m'; rst=$'\033[0m'

# 色コードは幅計算に含めないため、プレーン文字列を指定幅で左詰めしてから色を付けるセル出力。
#   $1: プレーン文字列  $2: 幅  $3: 色コード（省略可）
cell() {
  local t="$1" w="$2" c="${3:-}" pad
  pad=$(( w - ${#t} )); (( pad < 0 )) && pad=0
  printf '%s%s%s%*s' "$c" "$t" "${c:+$rst}" "$pad" ""
}

printf '%-44s %-24s %-14s %s\n' "REPO" "BRANCH" "AHEAD/BEHIND" "DIRTY"
printf '%-44s %-24s %-14s %s\n' "----" "------" "------------" "-----"

while IFS= read -r path; do
  [[ -z "$path" ]] && continue
  dir="$path"
  if [[ ! -e "$dir/.git" ]]; then
    printf '%-44s ' "$path"; cell "(未取得)" 0 "$dim"; printf '\n'
    continue
  fi

  cur="$(git -C "$dir" symbolic-ref --quiet --short HEAD 2>/dev/null || true)"
  if [[ -z "$cur" ]]; then
    branch_plain="DETACHED $(git -C "$dir" rev-parse --short HEAD 2>/dev/null)"; branch_color="$ylw"
  else
    branch_plain="$cur"; branch_color=""
  fi

  upstream="$(git -C "$dir" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)"
  if [[ -n "$upstream" ]]; then
    counts="$(git -C "$dir" rev-list --left-right --count "${upstream}...HEAD" 2>/dev/null || echo '0	0')"
    behind="$(printf '%s' "$counts" | awk '{print $1}')"
    ahead="$(printf '%s' "$counts" | awk '{print $2}')"
    ab_plain="+${ahead}/-${behind}"; ab_color=""
  else
    ab_plain="—"; ab_color="$dim"
  fi

  if [[ -n "$(git -C "$dir" status --porcelain 2>/dev/null)" ]]; then
    dirty_plain="● dirty"; dirty_color="$red"
  else
    dirty_plain="clean"; dirty_color="$grn"
  fi

  printf '%-44s ' "$path"
  cell "$branch_plain" 24 "$branch_color"; printf ' '
  cell "$ab_plain" 14 "$ab_color"; printf ' '
  cell "$dirty_plain" 0 "$dirty_color"; printf '\n'
done < <(ws_toplevel_paths)
