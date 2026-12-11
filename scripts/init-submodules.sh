#!/usr/bin/env bash
#
# 初回セットアップ。全サブモジュールを取得し、既定ブランチで最新化する。
#
#   ./scripts/init-submodules.sh
#
# clone（--init）は記録コミットへ detached でチェックアウトされる。そのままだと
# 作業しづらいので、取得後に sync と同じ更新処理を通し、
# 各サブモジュールを既定ブランチ（既定ブランチ）の先端に乗せる。
# 並列度は SYNC_JOBS で上書き可能。
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
# shellcheck source=scripts/_common.sh
source "$ROOT/scripts/_common.sh"

ws_setup_git_auth

if [[ ! -f .gitmodules ]]; then
  echo "⚠️  .gitmodules がありません。make add REPO=owner/name で追加してください。"
  exit 0
fi

echo "📥 全サブモジュールを並列 clone（jobs=${SYNC_JOBS:-16}）..."
# 未取得サブモジュールを記録コミットへ並列クローン（--jobs が clone を並列化する）。
git submodule update --init --recursive --jobs "${SYNC_JOBS:-16}"

echo "⬇️  リモートを並列 fetch..."
ws_parallel_fetch "${SYNC_JOBS:-}"

echo "🔁 各サブモジュールを既定ブランチへ乗せて最新化..."
while IFS= read -r path; do
  [[ -z "$path" ]] && continue
  ws_sync_update "$path"
done < <(ws_toplevel_paths)

echo "📌 ネスト submodule を記録値へ揃える..."
ws_pin_nested

echo ""
echo "✅ 初期化完了。ブランチ状況は make branch-status で確認できます。"
