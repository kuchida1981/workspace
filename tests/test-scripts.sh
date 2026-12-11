#!/usr/bin/env bash
#
# workspace スクリプト群の自己完結型テストスイート（外部ツール不要）。
# ローカルに一時 bare リポジトリ群を作成して init / sync / reset / branch-status / auth を検証する。
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_BASE="$(mktemp -d "${TMPDIR:-/tmp}/ws-test.XXXXXX")"
trap 'rm -rf "$TMP_BASE"' EXIT

export GIT_AUTHOR_NAME="Test User"
export GIT_AUTHOR_EMAIL="test@example.com"
export GIT_COMMITTER_NAME="Test User"
export GIT_COMMITTER_EMAIL="test@example.com"
# Git 2.38+ で file:// からの submodule clone を許可する
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0="protocol.file.allow"
export GIT_CONFIG_VALUE_0="always"

passed=0
failed=0

assert_eq() {
  local expected="$1" actual="$2" msg="$3"
  if [[ "$expected" != "$actual" ]]; then
    echo "  ❌ FAIL: $msg (expected='$expected', actual='$actual')" >&2
    return 1
  fi
}

assert_contains() {
  local haystack="$1" needle="$2" msg="$3"
  if [[ "$haystack" != *"$needle"* ]]; then
    echo "  ❌ FAIL: $msg (missing '$needle' in output)" >&2
    printf '%s\n' "$haystack" | sed 's/^/    | /' >&2
    return 1
  fi
}

run_test() {
  local name="$1"
  echo "▶ $name"
  if ( set -euo pipefail; "$name" ); then
    echo "  ✅ PASS"
    passed=$((passed + 1))
  else
    echo "  ❌ FAIL: $name" >&2
    failed=$((failed + 1))
  fi
}

# 1. HTTPS + PAT 認証セットアップの検証
test_git_auth_https_and_pat() {
  local dir="$TMP_BASE/auth-https"
  mkdir -p "$dir"
  git -C "$dir" init -q
  git -C "$dir" remote add origin "https://github.com/example/workspace.git"

  cd "$dir"
  # shellcheck source=scripts/_common.sh
  source "$ROOT/scripts/_common.sh"

  unset GITHUB_TOKEN GH_TOKEN GIT_ASKPASS
  export GITHUB_PERSONAL_ACCESS_TOKEN="dummy-pat-123"
  export WS_GIT_PROTOCOL="auto"

  ws_setup_git_auth

  assert_eq "dummy-pat-123" "${GH_TOKEN:-}" "GH_TOKEN should fall back to GITHUB_PERSONAL_ACCESS_TOKEN"
  assert_eq "0" "${GIT_TERMINAL_PROMPT:-}" "GIT_TERMINAL_PROMPT should be 0"
  [[ -n "${GIT_ASKPASS:-}" && -x "$GIT_ASKPASS" ]] || { echo "  ❌ GIT_ASKPASS not executable" >&2; return 1; }
  assert_eq "x-access-token" "$("$GIT_ASKPASS" "Username for 'https://github.com': ")" "askpass username"
  assert_eq "dummy-pat-123" "$("$GIT_ASKPASS" "Password for 'https://github.com': ")" "askpass password"

  # 既存の protocol.file.allow (index 0) を保持したまま insteadOf が追記されていること
  local found_insteadof=0 i k v
  for (( i = 0; i < GIT_CONFIG_COUNT; i++ )); do
    k="GIT_CONFIG_KEY_${i}"; v="GIT_CONFIG_VALUE_${i}"
    if [[ "${!k:-}" == "url.https://github.com/.insteadOf" && "${!v:-}" == "git@github.com:" ]]; then
      found_insteadof=1
    fi
  done
  assert_eq "1" "$found_insteadof" "insteadOf should be appended to GIT_CONFIG_*"

  local askpass_path="$GIT_ASKPASS"
  ws_cleanup_git_auth
  [[ ! -e "$askpass_path" ]] || { echo "  ❌ askpass file not cleaned up" >&2; return 1; }
}

# 2. WS_GIT_PROTOCOL=ssh で明示的に SSH 維持できること
test_git_auth_ssh_override() {
  local dir="$TMP_BASE/auth-ssh"
  mkdir -p "$dir"
  git -C "$dir" init -q
  git -C "$dir" remote add origin "https://github.com/example/workspace.git"

  cd "$dir"
  # shellcheck source=scripts/_common.sh
  source "$ROOT/scripts/_common.sh"

  local before_count="$GIT_CONFIG_COUNT"
  export WS_GIT_PROTOCOL="ssh"
  unset GIT_ASKPASS
  ws_setup_git_auth

  assert_eq "$before_count" "$GIT_CONFIG_COUNT" "WS_GIT_PROTOCOL=ssh should not append insteadOf"
  [[ -z "${GIT_ASKPASS:-}" ]] || { echo "  ❌ GIT_ASKPASS should not be set in ssh mode" >&2; return 1; }
}

# 3. 未知の WS_GIT_PROTOCOL 指定時は auto 判定へフォールバックすること
test_git_auth_invalid_protocol_fallback_to_auto() {
  local dir="$TMP_BASE/auth-invalid"
  mkdir -p "$dir"
  git -C "$dir" init -q
  git -C "$dir" remote add origin "https://github.com/example/workspace.git"

  cd "$dir"
  # shellcheck source=scripts/_common.sh
  source "$ROOT/scripts/_common.sh"

  local before_count="$GIT_CONFIG_COUNT"
  export WS_GIT_PROTOCOL="invalid-mode"
  local warn_out
  warn_out="$(ws_should_use_https 2>&1)"
  assert_contains "$warn_out" "auto として扱います" "should warn on unknown WS_GIT_PROTOCOL"
  ws_setup_git_auth 2>/dev/null
  (( GIT_CONFIG_COUNT > before_count )) || { echo "  ❌ unknown WS_GIT_PROTOCOL should fall back to auto (https for https origin)" >&2; return 1; }
}

# テスト用の hub + submodule(sub-a) 環境を構築し、ワークスペースパスを返す
setup_workspace_fixture() {
  local base="$1"
  mkdir -p "$base"

  # 1) sub-a の bare repo と初期コミット
  git init --bare -q -b main "$base/sub-a.bare"
  git clone -q "$base/sub-a.bare" "$base/sub-a-seed"
  echo "init" > "$base/sub-a-seed/README.md"
  git -C "$base/sub-a-seed" add README.md
  git -C "$base/sub-a-seed" commit -q -m "initial commit"
  git -C "$base/sub-a-seed" push -q origin main

  # 2) hub の bare repo と sub-a 登録
  git init --bare -q -b master "$base/hub.bare"
  git clone -q "$base/hub.bare" "$base/hub-seed"
  mkdir -p "$base/hub-seed/scripts"
  cp "$ROOT/scripts/"*.sh "$base/hub-seed/scripts/"
  git -C "$base/hub-seed" submodule add -q -b main "$base/sub-a.bare" repos/sub-a
  git -C "$base/hub-seed" config -f .gitmodules submodule.sub-a.ignore all
  git -C "$base/hub-seed" add .
  git -C "$base/hub-seed" commit -q -m "add sub-a"
  git -C "$base/hub-seed" push -q origin master

  # 3) テスト用作業 clone（init 前）
  git clone -q "$base/hub.bare" "$base/ws"
}

# 3. init-submodules.sh と sync-submodules.sh の主要ライフサイクル検証
test_init_and_sync_lifecycle() {
  local base="$TMP_BASE/lifecycle"
  setup_workspace_fixture "$base"
  local ws="$base/ws" seed="$base/sub-a-seed"
  local sub="$ws/repos/sub-a"
  export WS_GIT_PROTOCOL="ssh"

  # (a) init-submodules.sh で既定ブランチ main に乗ること
  local out
  out="$("$ws/scripts/init-submodules.sh")"
  assert_contains "$out" "初期化完了" "init should complete"
  assert_eq "main" "$(git -C "$sub" symbolic-ref --short HEAD)" "init should checkout main"

  # (b) 生きているブランチの ff 追従
  git -C "$sub" checkout -q -b feat/live
  echo "v1" > "$sub/live.txt"
  git -C "$sub" add live.txt
  git -C "$sub" commit -q -m "live v1"
  git -C "$sub" push -q -u origin feat/live

  git -C "$seed" fetch -q origin
  git -C "$seed" checkout -q -b feat/live origin/feat/live
  echo "v2" > "$seed/live2.txt"
  git -C "$seed" add live2.txt
  git -C "$seed" commit -q -m "live v2 from remote"
  git -C "$seed" push -q origin feat/live

  out="$("$ws/scripts/sync-submodules.sh")"
  assert_contains "$out" "feat/live を ff" "sync should fast-forward live branch"
  [[ -f "$sub/live2.txt" ]] || { echo "  ❌ live2.txt missing after ff" >&2; return 1; }

  # (c) dirty な作業ツリーはスキップされること
  echo "wip" > "$sub/dirty.txt"
  out="$("$ws/scripts/sync-submodules.sh")"
  assert_contains "$out" "作業中の変更あり → スキップ" "sync should skip dirty worktree"
  rm -f "$sub/dirty.txt"

  # (d) リモートと分岐したブランチは ff 不可警告で壊さないこと
  echo "local-div" > "$sub/local-div.txt"
  git -C "$sub" add local-div.txt
  git -C "$sub" commit -q -m "local diverge"
  echo "remote-div" > "$seed/remote-div.txt"
  git -C "$seed" add remote-div.txt
  git -C "$seed" commit -q -m "remote diverge"
  git -C "$seed" push -q origin feat/live

  out="$("$ws/scripts/sync-submodules.sh")"
  assert_contains "$out" "ff 不可" "sync should warn on diverged branch"

  # (e) 死んだブランチ（main へマージ済み）→ main へ戻ること
  git -C "$sub" checkout -q main
  git -C "$sub" checkout -q -b feat/merged
  echo "merged" > "$sub/merged.txt"
  git -C "$sub" add merged.txt
  git -C "$sub" commit -q -m "feat merged"
  git -C "$sub" push -q -u origin feat/merged

  git -C "$seed" fetch -q --prune origin
  git -C "$seed" checkout -q main
  git -C "$seed" merge -q --no-ff origin/feat/merged -m "merge feat/merged"
  git -C "$seed" push -q origin main
  git -C "$seed" push -q origin --delete feat/merged

  out="$("$ws/scripts/sync-submodules.sh")"
  assert_contains "$out" "feat/merged は main にマージ済み" "sync should detect merge into main"
  assert_eq "main" "$(git -C "$sub" symbolic-ref --short HEAD)" "sync should return to main"

  # (f) 死んだブランチ（親ブランチ feat/parent へマージ済み）→ feat/parent へ戻ること
  git -C "$seed" checkout -q main
  git -C "$seed" checkout -q -b feat/parent
  echo "parent" > "$seed/parent.txt"
  git -C "$seed" add parent.txt
  git -C "$seed" commit -q -m "parent base"
  git -C "$seed" push -q origin feat/parent

  git -C "$sub" fetch -q origin
  git -C "$sub" checkout -q -b feat/child origin/feat/parent
  echo "child" > "$sub/child.txt"
  git -C "$sub" add child.txt
  git -C "$sub" commit -q -m "child work"
  git -C "$sub" push -q -u origin feat/child

  git -C "$seed" fetch -q origin
  git -C "$seed" merge -q --no-ff origin/feat/child -m "merge child into parent"
  git -C "$seed" push -q origin feat/parent
  git -C "$seed" push -q origin --delete feat/child

  out="$("$ws/scripts/sync-submodules.sh")"
  assert_contains "$out" "feat/child は feat/parent にマージ済み" "sync should detect merge into parent branch"
  assert_eq "feat/parent" "$(git -C "$sub" symbolic-ref --short HEAD)" "sync should switch to feat/parent"

  # (g) 親ブランチより遅れ警告
  git -C "$sub" checkout -q -b feat/behind origin/feat/parent
  echo "behind-work" > "$sub/behind.txt"
  git -C "$sub" add behind.txt
  git -C "$sub" commit -q -m "behind work"
  git -C "$sub" push -q -u origin feat/behind

  echo "parent-ahead" > "$seed/parent-ahead.txt"
  git -C "$seed" add parent-ahead.txt
  git -C "$seed" commit -q -m "parent ahead"
  git -C "$seed" push -q origin feat/parent

  out="$("$ws/scripts/sync-submodules.sh")"
  assert_contains "$out" "feat/parent より 1 コミット遅れ" "sync should warn when behind nearest parent"
}

# 4. reset-submodules.sh の stash 退避と既定ブランチ復帰の検証
test_reset_stashes_dirty_and_returns_to_default() {
  local base="$TMP_BASE/reset"
  setup_workspace_fixture "$base"
  local ws="$base/ws"
  local sub="$ws/repos/sub-a"
  export WS_GIT_PROTOCOL="ssh"

  "$ws/scripts/init-submodules.sh" >/dev/null
  git -C "$sub" checkout -q -b feat/wip
  echo "untracked" > "$sub/untracked.txt"

  local out
  out="$("$ws/scripts/reset-submodules.sh")"
  assert_contains "$out" "stash 退避" "reset should report stashing dirty work"
  assert_eq "main" "$(git -C "$sub" symbolic-ref --short HEAD)" "reset should return to main"
  [[ ! -e "$sub/untracked.txt" ]] || { echo "  ❌ untracked.txt should be stashed" >&2; return 1; }
  assert_contains "$(git -C "$sub" stash list)" "make reset: feat/wip から退避" "stash entry should exist"
}

# 5. branch-status.sh の出力検証
test_branch_status_output() {
  local base="$TMP_BASE/status"
  setup_workspace_fixture "$base"
  local ws="$base/ws"
  local sub="$ws/repos/sub-a"
  export WS_GIT_PROTOCOL="ssh"

  local out
  out="$("$ws/scripts/branch-status.sh")"
  assert_contains "$out" "(未取得)" "status should show uninitialized"

  "$ws/scripts/init-submodules.sh" >/dev/null
  out="$("$ws/scripts/branch-status.sh")"
  assert_contains "$out" "repos/sub-a" "status should list sub-a"
  assert_contains "$out" "main" "status should show main branch"
  assert_contains "$out" "clean" "status should show clean"

  echo "dirty" > "$sub/dirty.txt"
  out="$("$ws/scripts/branch-status.sh")"
  assert_contains "$out" "dirty" "status should show dirty"
}

run_test test_git_auth_https_and_pat
run_test test_git_auth_ssh_override
run_test test_git_auth_invalid_protocol_fallback_to_auto
run_test test_init_and_sync_lifecycle
run_test test_reset_stashes_dirty_and_returns_to_default
run_test test_branch_status_output

echo ""
echo "テスト結果: ${passed} 件成功 / ${failed} 件失敗"
(( failed == 0 ))
