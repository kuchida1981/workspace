#!/usr/bin/env bash
#
# 全サブモジュールを「既定ブランチの最新」へ戻す。
#
#   ./scripts/reset-submodules.sh
#
# sync との違い: sync は生きている作業ブランチを維持して ff するが、reset は
# どのブランチにいても全リポを既定ブランチへ切り替えて最新化する。
# 「作業中のブランチがあっても、一旦全部まっさらな状態から始めたい」ときに使う。
#
#   - 未コミットの変更は stash に退避してから移動する（捨てない）。
#     復帰は各リポで: git switch <元ブランチ> && git stash pop
#   - ローカルブランチ自体は消さない（checkout し直せば戻れる）
#   - submodule ポインタは一切動かさない（ignore = all。sync と同じ）
#
#   fetch は重いので「全リポ 1 波」の並列 fetch で高速化する。
#   並列度は SYNC_JOBS で上書き可能（既定: fetch は対象数に自動スケール）。
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
# shellcheck source=scripts/_common.sh
source "$ROOT/scripts/_common.sh"

ws_setup_git_auth

if [[ ! -f .gitmodules ]]; then
  echo "⚠️  .gitmodules がありません。まだサブモジュールが登録されていない可能性があります。"
  echo "    make add REPO=owner/name で追加してください。"
  exit 0
fi

echo "🔄 サブモジュール定義を同期..."
git submodule sync --recursive >/dev/null

echo "⬇️  リモートを並列 fetch..."
ws_parallel_fetch "${SYNC_JOBS:-}"

echo "🧹 全サブモジュールを既定ブランチの最新へ戻す（未コミット変更は stash に退避）..."
WS_RESET_STASHED=0
while IFS= read -r path; do
  [[ -z "$path" ]] && continue
  ws_reset_update "$path"
done < <(ws_toplevel_paths)

echo "📌 ネスト submodule を記録値へ揃える（各サブモジュール内の -dirty 防止）..."
ws_pin_nested

echo ""
echo "✅ 完了。ブランチ状況は make branch-status で確認できます。"
if (( WS_RESET_STASHED > 0 )); then
  echo "   💾 ${WS_RESET_STASHED} リポの未コミット変更を stash に退避しました。"
  echo "      復帰するには対象リポで: git switch <元ブランチ> && git stash pop（一覧: git stash list）"
fi
